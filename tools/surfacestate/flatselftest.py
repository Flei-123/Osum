#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Self-test of the flat measures on synthetic pictures: a wash that follows the ideal arc is clean; a square or a smaller corner
(the angular outline of the Boss finding) and a bigger one are caught by the corner error."""
import os
import tempfile

import flatmeasure as fm
import measure as m

GROUND = 30
WASH = 44
SIZE = 70
BOX = (12, 12, 40, 40)     # x, y, w, h
RADIUS = 6


def synthetic(path, wash_radius):
    """Ground grey with a wash whose edge is anti-aliased by the exact coverage of a rounded box of `wash_radius`."""
    shape = fm.Box(BOX[0], BOX[1], BOX[2], BOX[3], wash_radius)
    rows = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = round(GROUND + (WASH - GROUND) * shape.coverage(x, y))
            rows.append(bytes((v, v, v)))
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (SIZE, SIZE) + b"".join(rows))


def error_of(directory, name, wash_radius):
    synthetic(os.path.join(directory, name + ".ppm"), wash_radius)
    pic = m.Pic(os.path.join(directory, name + ".ppm"))
    flat = m.Pic(os.path.join(directory, "ground.ppm"))
    shape = fm.Box(BOX[0], BOX[1], BOX[2], BOX[3], RADIUS)
    return fm.corner_error(shape, lambda x, y: fm.luma_change(pic, flat, x, y, 1), WASH - GROUND)


def expect(label, ok):
    print("  %s  %s" % ("OK  " if ok else "FAIL", label))
    return 0 if ok else 1


def run():
    fails = 0
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, "ground.ppm"), "wb") as f:
            f.write(b"P6\n%d %d\n255\n" % (SIZE, SIZE) + bytes((GROUND,)) * (SIZE * SIZE * 3))
        excess, deficit = error_of(d, "ideal", RADIUS)
        fails += expect("ideal wash: corner error %.1f / %.1f" % (excess, deficit), excess < 0.5 and deficit < 0.5)
        excess, _ = error_of(d, "square", 0)
        fails += expect("square wash: %.1f px too much" % excess, excess > 2 * 2.0)
        excess, _ = error_of(d, "small", RADIUS // 2)
        fails += expect("smaller radius: %.1f px too much" % excess, excess > 2.0)
        _, deficit = error_of(d, "big", RADIUS + 5)
        fails += expect("bigger radius: %.1f px missing" % deficit, deficit > 2.0)
    print("SELFTEST: %d failed" % fails)
    return 1 if fails else 0
