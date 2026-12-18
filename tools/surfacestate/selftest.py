#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Self-test of the measures on synthetic tiles: the ideal arc is clean, a square or a smaller corner is caught."""
import math
import os
import tempfile

import measure as m

GROUND = (24, 24, 27)
FILL = (63, 63, 70)
ACCENT = (214, 64, 69)
SIZE = 60
BOX = (10, 10, 49, 49)    # x0, y0, x1, y1 (40 px square tile)
RADIUS = 8


def inside_arc(x, y, box, radius):
    x0, y0, x1, y1 = box
    cx = min(max(x + 0.5, x0 + radius), x1 + 1 - radius)
    cy = min(max(y + 0.5, y0 + radius), y1 + 1 - radius)
    return x0 <= x <= x1 and y0 <= y <= y1 and math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= radius


def synthetic(path, fill_radius, rim_radius=None, rim=None):
    """A tile whose fill follows `fill_radius`; an optional 1 px `rim` colour follows `rim_radius`."""
    rows = []
    for y in range(SIZE):
        for x in range(SIZE):
            c = GROUND
            if inside_arc(x, y, BOX, fill_radius):
                c = FILL
            if rim is not None:
                outer = inside_arc(x, y, BOX, rim_radius)
                inner = inside_arc(x, y, (BOX[0] + 1, BOX[1] + 1, BOX[2] - 1, BOX[3] - 1), max(rim_radius - 1, 0))
                if outer and not inner:
                    c = rim
            rows.append(bytes(c))
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (SIZE, SIZE) + b"".join(rows))


def measure_case(directory, name, **kw):
    path = os.path.join(directory, name + ".ppm")
    synthetic(path, **kw)
    pic = m.Pic(path)
    tile = m.Tile(BOX[0], BOX[1], BOX[2], BOX[3], RADIUS, GROUND)
    return pic, tile


def run():
    fails = 0
    with tempfile.TemporaryDirectory() as d:
        pic, tile = measure_case(d, "ideal", fill_radius=RADIUS)
        ok = m.corner_violations(pic, tile) == (0, 0)
        print("  %s  ideal arc: no violation" % ("OK  " if ok else "FAIL"))
        fails += not ok
        pic, tile = measure_case(d, "square", fill_radius=0)
        out, _ = m.corner_violations(pic, tile)
        print("  %s  square corners: %d pixels outside the arc" % ("OK  " if out > 10 else "FAIL", out))
        fails += out <= 10
        pic, tile = measure_case(d, "small", fill_radius=RADIUS // 2)
        out, _ = m.corner_violations(pic, tile)
        print("  %s  smaller radius: %d pixels outside the arc" % ("OK  " if out > 4 else "FAIL", out))
        fails += out <= 4
        pic, tile = measure_case(d, "bigger", fill_radius=RADIUS + 5)
        _, hole = m.corner_violations(pic, tile)
        print("  %s  bigger radius: %d ground pixels inside the arc" % ("OK  " if hole >= 3 else "FAIL", hole))
        fails += hole < 3
        pic, tile = measure_case(d, "rim", fill_radius=RADIUS, rim_radius=RADIUS, rim=ACCENT)
        low, high = m.ring_corner_range(pic, tile)
        ok = high <= 1.0 and low >= -2.0 and set(m.ring_thickness(pic, tile).values()) == {1}
        print("  %s  concentric rim: corner band %.1f..%.1f px, thickness 1" % ("OK  " if ok else "FAIL", low, high))
        fails += not ok
        pic, tile = measure_case(d, "rimsmall", fill_radius=RADIUS, rim_radius=3, rim=ACCENT)
        low, high = m.ring_corner_range(pic, tile)
        ok = high > 1.0
        print("  %s  rim with another radius: corner pixels %.1f px outside the arc" % ("OK  " if ok else "FAIL", high))
        fails += not ok
    print("SELFTEST: %d failed" % fails)
    return 1 if fails else 0
