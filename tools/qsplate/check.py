#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Quick settings tiles: nothing may be painted behind the label of a tile (the plate stops above the label).

usage: check.py <serial.txt> <scale> <picture.ppm>...
Geometry comes from the panel's own report (`qs: open`, `qs: kachel`, `qs: plate`); every picture is checked against it.
A `fuiscene: sheet_rule_overflow` line (a window lost style rules, e.g. the flat tile rules) is a FAIL of its own.
Prints one OK/FAIL line per picture and tile row; exit status 1 on any FAIL.
"""
import re
import sys

COLOUR_TOL = 8
LABEL_PROBES = 4
LABEL_PROBE_STEP = 4  # points between two probes down the label band
EDGE_MARGIN = 2  # points from the cell edge, inside the label band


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


def kv(line):
    return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", line)}


def last_by_tile(lines, prefix):
    got = {}
    for line in lines:
        if line.startswith(prefix):
            d = kv(line)
            if "n" in d and "x" in d:
                got[d["n"]] = d
    return got


def dist(a, b):
    return abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])


def check_picture(path, scale, panel, cells, plates):
    width, _height, pix = read_ppm(path)

    def px(x, y):
        o = (y * width + x) * 3
        return pix[o], pix[o + 1], pix[o + 2]

    qx, qy, qw, qh = panel
    bg = px(qx + 3 * scale, qy + qh // 2)
    bad = []
    for n, cell in sorted(cells.items()):
        x, y = qx + cell["x"], qy + cell["y"]
        label_y = y + plates[n]["h"] + 3 * scale
        probes = []
        for k in range(LABEL_PROBES):
            yy = label_y + k * LABEL_PROBE_STEP * scale
            probes += [px(x + scale, yy), px(x + cell["w"] - EDGE_MARGIN * scale, yy)]
        if any(dist(p, bg) > COLOUR_TOL for p in probes):
            bad.append(n)
    return bad


def main(argv):
    lines = [l for l in open(argv[1], errors="replace").read().splitlines()]
    scale = max(1, int(float(argv[2])))
    opens = [kv(l) for l in lines if l.startswith("qs: open ")]
    cells, plates = last_by_tile(lines, "qs: kachel n="), last_by_tile(lines, "qs: plate n=")
    if not opens or len(cells) < 3 or len(plates) < len(cells):
        print("FAIL  no panel geometry in the report")
        return 1
    panel = tuple(opens[-1][k] for k in ("x", "y", "w", "h"))
    overflow = [l for l in lines if l.startswith("fuiscene: sheet_rule_overflow")]
    failed = len(overflow)
    print(("FAIL  the style sheet refused rules: %s" % overflow[0]) if overflow
          else "OK    no window lost style rules")
    for path in argv[3:]:
        bad = check_picture(path, scale, panel, cells, plates)
        failed += bool(bad)
        print(("FAIL  %s: plate or tint behind the label of tile(s) %s" % (path, bad)) if bad
              else "OK    %s: no plate behind the labels" % path)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
