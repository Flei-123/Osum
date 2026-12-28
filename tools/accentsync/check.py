#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

ACCENT = re.compile(r"settings: accent hex=([0-9a-f]{6}) rc=(\d) own=(\d+)")
PICTURES = ("01-accent-a", "02-accent-b", "03-qs-open")
QS_OPEN = re.compile(r"qs: open x=(\d+) y=(\d+)")
QS_TILE = re.compile(r"qs: kachel n=\d+ slot=(?:[2-9]) x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
LABEL_SHIFT = 0
BAND_FIRST = 1
BAND_LAST = 3
EDGE_INSET = 8
GHOST_STEP = 50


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


def luma(picture, x, y):
    width, _, px = picture
    o = (y * width + x) * 3
    return (299 * px[o] + 587 * px[o + 1] + 114 * px[o + 2]) // 1000


def ghost_rows(picture, log):
    opened = QS_OPEN.search(log)
    if not opened:
        return ["no 'qs: open' line"]
    ox, oy = int(opened.group(1)), int(opened.group(2))
    failures = []
    for tx, ty, tw, th in QS_TILE.findall(log[opened.start():]):
        x0 = ox + int(tx) + EDGE_INSET
        x1 = ox + int(tx) + int(tw) - EDGE_INSET
        for row in range(BAND_FIRST, BAND_LAST + 1):
            y = oy + int(ty) + int(th) + LABEL_SHIFT + row
            values = [luma(picture, x, y) for x in range(x0, x1)]
            if max(abs(a - b) for a, b in zip(values, values[1:])) > GHOST_STEP:
                failures.append("tile at %s,%s: text between plate and label (row +%d)" % (tx, ty, row))
                break
    return failures


def judge(log):
    picks = ACCENT.findall(log)
    failures = []
    if len(picks) < 2:
        return ["expected two accent writes, log has %d" % len(picks)]
    for hex_value, rc, own in picks[:2]:
        if rc != "1":
            failures.append("accent %s: theme.conf write failed (rc=%s)" % (hex_value, rc))
        if int(hex_value, 16) != int(own):
            failures.append("accent %s: reload applied %06x instead" % (hex_value, int(own)))
    if picks[0][0] == picks[1][0]:
        failures.append("both swatches wrote the same accent %s" % picks[0][0])
    return failures


def shifted_refused(picture, log):
    global LABEL_SHIFT
    LABEL_SHIFT = 12
    try:
        return bool(ghost_rows(picture, log))
    finally:
        LABEL_SHIFT = 0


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
    missing = [n for n in PICTURES if not os.path.exists(os.path.join(run_dir, n + ".ppm"))]
    if missing:
        print("  FAIL  pictures missing: %s" % " ".join(missing))
        return 1
    ok = report("accent swatches write /etc/theme.conf without the scheme list page", judge(log))
    qs = read_ppm(os.path.join(run_dir, PICTURES[2] + ".ppm"))
    ok &= report("Quick Settings tiles carry no stray label text above the real label", ghost_rows(qs, log))
    ok &= report("counter-proof: a band inside the real label is refused",
                 [] if QS_TILE.search(log) and shifted_refused(qs, log) else ["accepted"])
    stale = ACCENT.sub("settings: accent gone=", log)
    ok &= report("counter-proof: a log without accent lines is refused", [] if judge(stale) else ["accepted"])
    unapplied = re.sub(r"own=\d+", "own=1", log)
    ok &= report("counter-proof: a reload that applies another accent is refused", [] if judge(unapplied) else ["accepted"])
    failed = log.replace(" rc=1", " rc=0")
    ok &= report("counter-proof: failed writes are refused", [] if judge(failed) else ["accepted"])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
