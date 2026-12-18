#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Self-test of the flat measures on synthetic pictures: a wash that follows the ideal arc is clean; a smaller or a square
corner (the second, angular outline of the Boss finding) and a smaller hole are caught."""
import os
import tempfile

import flatmeasure as fm
import measure as m

GROUND = (30, 30, 34)
WASH = (45, 45, 49)
SIZE = 70
BOX = (12, 12, 40, 40)     # x, y, w, h
RADIUS = 6


def synthetic(path, wash_radius, with_wash=True):
    box = fm.Box(BOX[0], BOX[1], BOX[2], BOX[3], wash_radius)
    rows = []
    for y in range(SIZE):
        for x in range(SIZE):
            inside = with_wash and box.x0 <= x <= box.x1 and box.y0 <= y <= box.y1 and box.arc_distance(x, y) <= 0
            rows.append(bytes(WASH if inside else GROUND))
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (SIZE, SIZE) + b"".join(rows))


def case(directory, name, wash_radius):
    synthetic(os.path.join(directory, name + ".ppm"), wash_radius)
    synthetic(os.path.join(directory, name + "-rest.ppm"), RADIUS, with_wash=False)
    return m.Pic(os.path.join(directory, name + ".ppm")), m.Pic(os.path.join(directory, name + "-rest.ppm"))


def run():
    fails = 0
    box = fm.Box(BOX[0], BOX[1], BOX[2], BOX[3], RADIUS)
    with tempfile.TemporaryDirectory() as d:
        pic, rest = case(d, "ideal", RADIUS)
        got = fm.shape_violations(pic, rest, box)
        print("  %s  ideal wash: no violation %s" % ("OK  " if got == (0, 0) else "FAIL", got))
        fails += got != (0, 0)
        pic, rest = case(d, "square", 0)
        ink, _ = fm.shape_violations(pic, rest, box)
        print("  %s  square wash: %d pixels outside the arc" % ("OK  " if ink > 10 else "FAIL", ink))
        fails += ink <= 10
        pic, rest = case(d, "small", 2)
        ink, _ = fm.shape_violations(pic, rest, box)
        print("  %s  smaller radius: %d pixels outside the arc" % ("OK  " if ink > 4 else "FAIL", ink))
        fails += ink <= 4
        pic, rest = case(d, "big", RADIUS + 5)
        _, hole = fm.shape_violations(pic, rest, box)
        print("  %s  bigger radius: %d unchanged pixels inside the arc" % ("OK  " if hole >= 3 else "FAIL", hole))
        fails += hole < 3
    print("SELFTEST: %d failed" % fails)
    return 1 if fails else 0
