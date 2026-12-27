#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

# The app island: around the floating glass the bar window shows the desktop, which does not follow the scheme.
TASKBAR = re.compile(r"taskbar: island 0 x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
SEGMENT = re.compile(r"settings: rect name=mode(\d) x=\d+ y=\d+ w=(\d+) h=(\d+) ax=(\d+) ay=(\d+)")
SCHEME = re.compile(r"settings: scheme mode=(\d+)")
QS_OPEN = "qs: open x="
DARK_TILE = re.compile(r"qs: kachel n=3 slot=\d+ x=\d+ y=\d+ w=\d+ h=\d+ an=(\d+)")
DARK_CLICK = re.compile(r"qs: tile n=3 to=\d+ rc=0")
MODE_LIGHT = 0
MODE_DARK = 1
DARK_MAX = 110
MIN_STEP = 40
BAND = 24
PICTURES = ("01-light", "02-dark-by-settings", "04-light-by-qs")


def read_ppm(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], fields[1], data[at + 1:]


def median_luma(picture, rect):
    width, height, px = picture
    x0, y0, w, h = rect
    values = []
    for y in range(max(0, y0), min(height, y0 + h)):
        for x in range(max(0, x0), min(width, x0 + w), 2):
            o = (y * width + x) * 3
            values.append((299 * px[o] + 587 * px[o + 1] + 114 * px[o + 2]) // 1000)
    values.sort()
    return values[len(values) // 2] if values else -1


def settings_band(log):
    rects = {int(m.group(1)): [int(g) for g in m.groups()[1:]] for m in SEGMENT.finditer(log)}
    if len(rects) < 3:
        return None
    w0, h0, ax0, ay0 = rects[0]
    w2, _, ax2, _ = rects[2]
    return (ax0, ay0 + h0 + 6, ax2 + w2 - ax0, BAND)


def judge(log, pictures):
    failures = []
    tb = TASKBAR.findall(log)
    band = settings_band(log)
    if not tb or band is None:
        return ["no taskbar island or no Settings mode rects in the log"]
    tb_rect = tuple(int(v) for v in tb[-1])
    luma = {n: (median_luma(p, tb_rect), median_luma(p, band)) for n, p in pictures.items()}
    for name in PICTURES:
        print("  luma %-22s taskbar=%3d settings=%3d" % (name, luma[name][0], luma[name][1]))
    light, dark, back = (luma[n] for n in PICTURES)
    for i, area in enumerate(("taskbar", "settings window")):
        if not (dark[i] <= DARK_MAX and light[i] - dark[i] >= MIN_STEP):
            failures.append("%s not dark after Settings > Dark (%d -> %d)" % (area, light[i], dark[i]))
        if back[i] - dark[i] < MIN_STEP:
            failures.append("%s not light after the Quick Settings tile (%d -> %d)" % (area, dark[i], back[i]))
    modes = [int(v) for v in SCHEME.findall(log)]
    if modes[:2] != [MODE_DARK, MODE_LIGHT]:
        failures.append("Settings scheme log %s, expected dark (picked) then light (followed)" % modes)
    qs_at = log.find(QS_OPEN)
    tiles = DARK_TILE.findall(log[qs_at:]) if qs_at >= 0 else []
    if not tiles or tiles[0] != "1":
        failures.append("Quick Settings dark tile did not show on after Settings > Dark (%s)" % tiles[:1])
    if not DARK_CLICK.search(log):
        failures.append("no 'qs: tile n=3 ... rc=0' (the dark tile click failed)")
    return failures


def report(title, failures):
    if failures:
        print("  FAIL  " + title)
        for f in failures:
            print("        " + f)
        return False
    print("  OK    " + title)
    return True


def main():
    serial, run_dir = sys.argv[1:3]
    log = open(serial, "rb").read().decode("latin1")
    names = PICTURES
    paths = {n: os.path.join(run_dir, n + ".ppm") for n in names}
    missing = [n for n, p in paths.items() if not os.path.exists(p)]
    if missing:
        print("  FAIL  pictures missing: %s" % " ".join(missing))
        return 1
    pictures = {n: read_ppm(p) for n, p in paths.items()}
    ok = report("Settings > Dark darkens taskbar and Settings, Quick Settings follows and switches back",
                judge(log, pictures))
    swapped = dict(pictures)
    swapped[PICTURES[0]], swapped[PICTURES[1]] = pictures[PICTURES[1]], pictures[PICTURES[0]]
    ok &= report("counter-proof: swapped pictures are refused", [] if judge(log, swapped) else ["accepted"])
    stale = SCHEME.sub("settings: scheme gone=", log)
    ok &= report("counter-proof: a log without scheme lines is refused", [] if judge(stale, pictures) else ["accepted"])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
