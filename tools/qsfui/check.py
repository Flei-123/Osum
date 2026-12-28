#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Quick settings panel: the boxes it reports against the mockup's measures, and the pictures against the boxes.

usage: check.py main  <serial.txt> <scale> <open.ppm> <switched.ppm> <tile> [--shift]
       check.py power <serial.txt> <scale> <power.ppm>
       check.py same  <serial.txt> <a.ppm> <b.ppm>
Prints one OK/FAIL line per point; exit status 1 on any FAIL. `--shift` moves every box half a tile (counter-proof).
"""
import re
import sys

# Points of design/control-center/control.css (kernel/user/qspanel/panel.fss).
PANEL_W, PAD, GAP = 448, 18, 12
SMALL_H, PER_ROW, FACE, TOOL, LEVEL_H = 54, 4, 46, 40, 50
LABEL_GAP, LABEL_H = 6, 18
FIRST_SMALL_SLOT = 2
MIN_SLIDER_W = 200
MIN_CONTRAST, INK_DIST, SIGN_INK = 4.5, 60, 40
BRIGHT_MIN, BRIGHT_MAX = 10, 200
# Mean difference of a pixel (sum of three channels) between two pictures of the same panel: the glass follows what is behind it.
SAME_MEAN = 6.0


class Picture:
    def __init__(self, path):
        data = open(path, "rb").read()
        fields, at = [], 2
        while len(fields) < 3:
            while data[at:at + 1].isspace():
                at += 1
            start = at
            while not data[at:at + 1].isspace():
                at += 1
            fields.append(int(data[start:at]))
        self.w, self.h, self.pix = fields[0], fields[1], data[at + 1:]

    def box(self, x, y, w, h):
        rows = range(max(y, 0), min(y + h, self.h))
        cols = range(max(x, 0), min(x + w, self.w))
        return [tuple(self.pix[(r * self.w + c) * 3:(r * self.w + c) * 3 + 3]) for r in rows for c in cols]


def dist(a, b):
    return sum(abs(p - q) for p, q in zip(a, b))


def luminance(c):
    def linear(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])


def contrast(a, b):
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def ground(pixels):
    """The colour between the letters: the channel medians, most of a label box is not ink."""
    return tuple(sorted(p[i] for p in pixels)[len(pixels) // 2] for i in range(3))


def numbers(line):
    return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", line)}


class Report:
    """The `qs:` lines of one boot (kernel/user/qspanel/qpreport.fi)."""

    def __init__(self, path):
        self.lines = open(path, "rb").read().decode("latin1").splitlines()

    def first(self, prefix):
        return next((numbers(l) for l in self.lines if l.startswith(prefix)), None)

    def rows(self, prefix):
        found = {}
        for line in self.lines:
            if line.startswith(prefix):
                d = numbers(line)
                if "x" in d:
                    found.setdefault(d["n"], d)
        return found


class Judge:
    def __init__(self):
        self.failed = False

    def say(self, good, words):
        self.failed |= not good
        print(("OK    " if good else "FAIL  ") + words)


def check_tiles(j, tiles, sc, panel):
    smalls = [t for _, t in sorted((t["slot"], t) for t in tiles.values() if t["slot"] >= FIRST_SMALL_SLOT)]
    j.say(3 <= len(smalls) <= 2 * PER_ROW, "%d small tiles, only those this machine has" % len(smalls))
    j.say(len({(t["w"], t["h"]) for t in smalls}) == 1, "all small tiles have one size")
    j.say(all(abs(t["h"] - SMALL_H * sc) <= 1 for t in smalls), "a small tile is %d points high" % SMALL_H)
    rows = sorted({t["y"] for t in smalls})
    counts = [sum(t["y"] == y for t in smalls) for y in rows]
    j.say(all(n == PER_ROW for n in counts[:-1]), "%d tiles to a row, the rest in the last one (%s)" % (PER_ROW, counts))
    lefts = sorted({t["x"] for t in smalls})
    steps = {b - a for a, b in zip(lefts, lefts[1:])}
    j.say(not steps or max(steps) - min(steps) <= 1, "the columns are equally far apart (%s)" % sorted(steps))
    j.say(abs(lefts[0] - PAD * sc) <= 2 * sc, "the first column starts at the padding (%d)" % lefts[0])
    for t in tiles.values():
        good = t["x"] >= PAD * sc - 1 and t["x"] + t["w"] <= panel["w"] - PAD * sc + 2 and t["y"] + t["h"] <= panel["h"] - PAD * sc
        j.say(good, "tile %d lies inside the padding (x %d w %d)" % (t["n"], t["x"], t["w"]))
    return smalls


def check_controls(j, report, sc, panel, shift):
    face = report.first("qs: face net")
    j.say(face and abs(face["w"] - FACE * sc) <= 1 and abs(face["h"] - FACE * sc) <= 1, "the network sign is a %d point square" % FACE)
    for name in ("light", "vol"):
        s = report.first("qs: slider " + name)
        if s:
            good = s["x"] + shift >= PAD * sc and s["x"] + shift + s["w"] <= panel["w"] - PAD * sc
            j.say(good and s["w"] >= MIN_SLIDER_W * sc, "slider %s fits and is long enough (x %d w %d)" % (name, s["x"], s["w"]))
    off, gear = report.first("qs: offbtn"), report.first("qs: allbtn")
    j.say(bool(off and gear), "gear and power button are on the page")
    if off and gear:
        j.say(off["x"] > gear["x"] and abs(off["w"] - TOOL * sc) <= 1, "the power button stands right of the gear")
        j.say(abs(off["x"] + shift + off["w"] + PAD * sc - panel["w"]) <= 2 * sc, "it ends at the right padding")
        j.say(abs(off["y"] + off["h"] + PAD * sc - panel["h"]) <= 2 * sc, "no empty space below the last row")


def check_values(j, report):
    system = report.first("qs: sys ")
    bright, volume = report.first("qs: bright is="), report.first("qs: vol is=")
    if bright:
        want = min(max(system["bright"], BRIGHT_MIN), BRIGHT_MAX)
        j.say(abs(bright["is"] - want) <= 1, "brightness slider %d, system %d" % (bright["is"], want))
    if volume:
        want = min(system["vol"], 100) if system["ready"] == 1 else 0
        j.say(volume["is"] == want, "volume slider %d, system %d" % (volume["is"], want))


def check_pictures(j, smalls, sc, panel, shot, switched, tile, shift):
    for t in smalls:
        x, y = panel["x"] + t["x"] + shift, panel["y"] + t["y"]
        inner = shot.box(x + 4 * sc, y + 4 * sc, t["w"] - 8 * sc, t["h"] - 8 * sc)
        plate = ground(inner)
        ink = sum(dist(p, plate) > INK_DIST for p in inner)
        j.say(ink >= SIGN_INK * sc * sc, "tile %d carries a sign (%d pixels)" % (t["n"], ink))
        label = shot.box(x, y + t["h"] + LABEL_GAP * sc, t["w"], LABEL_H * sc)
        behind = ground(label)
        best = max((contrast(p, behind) for p in label), default=0)
        j.say(best >= MIN_CONTRAST, "tile %d: its name below it reads with contrast %.1f" % (t["n"], best))
    t = next((t for t in smalls if t["n"] == tile), None)
    if t is None:
        j.say(False, "tile %d is not on the page" % tile)
        return
    corner = (panel["x"] + t["x"] + 8 * sc, panel["y"] + t["y"] + t["h"] // 2, 4 * sc, 4 * sc)
    a, b = ground(shot.box(*corner)), ground(switched.box(*corner))
    j.say(dist(a, b) > INK_DIST // 2, "tile %d changes its colour when it is switched (%s -> %s)" % (tile, a, b))


def check_main(argv):
    shift_wanted = "--shift" in argv
    serial, scale, opened, switched, tile = [a for a in argv if not a.startswith("--")]
    report, sc, j = Report(serial), int(scale), Judge()
    panel = report.first("qs: open ")
    tiles = report.rows("qs: kachel n=")
    if not panel or not tiles:
        j.say(False, "the panel did not report its boxes")
        return j
    j.say(panel["w"] == PANEL_W * sc, "the panel is %d points wide" % PANEL_W)
    shift = SMALL_H * sc if shift_wanted else 0
    for t in tiles.values():
        t["x"] += shift
    smalls = check_tiles(j, tiles, sc, panel)
    check_controls(j, report, sc, panel, shift)
    check_values(j, report)
    check_pictures(j, smalls, sc, panel, Picture(opened), Picture(switched), int(tile), 0)
    return j


def check_power(argv):
    serial, scale, path = argv
    report, sc, j = Report(serial), int(scale), Judge()
    rows, geo = report.rows("qs: pwrow n="), [numbers(l) for l in report.lines if l.startswith("qs: power page ")]
    j.say(len(rows) == 3 and bool(geo), "the battery button opens the energy modes (%d rows)" % len(rows))
    j.say(report.first("qs: saver") is not None, "the page has the switch of the battery saver")
    if not rows or not geo:
        return j
    # The window moves when the page has another height: the last place reported before the page's rows is the page's.
    at = next(i for i, l in enumerate(report.lines) if l.startswith("qs: pwrow n="))
    panel = [numbers(l) for l in report.lines[:at] if l.startswith("qs: geo ")][-1]
    shot = Picture(path)
    marks = []
    for n, r in sorted(rows.items()):
        right = shot.box(panel["x"] + r["x"] + r["w"] - 44 * sc, panel["y"] + r["y"] + 8 * sc, 36 * sc, r["h"] - 16 * sc)
        plate = ground(right)
        if sum(dist(p, plate) > INK_DIST for p in right) >= SIGN_INK // 2 * sc:
            marks.append(n)
    j.say(len(marks) == 1, "one energy mode carries the tick (%s)" % marks)
    return j


def check_same(argv):
    serial, path_a, path_b = argv
    report, j = Report(serial), Judge()
    panel = report.first("qs: open ")
    a, b = (Picture(p).box(panel["x"], panel["y"], panel["w"], panel["h"]) for p in (path_a, path_b))
    mean = sum(dist(p, q) for p, q in zip(a, b)) / max(len(a), 1)
    j.say(mean <= SAME_MEAN, "both pictures of the panel look the same (mean difference %.2f)" % mean)
    return j


CHECKS = {"main": check_main, "power": check_power, "same": check_same}

if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in CHECKS:
        sys.exit(__doc__)
    sys.exit(1 if CHECKS[sys.argv[1]](sys.argv[2:]).failed else 0)
