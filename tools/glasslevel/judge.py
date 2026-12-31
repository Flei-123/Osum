#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compares the pictures of one boot.

usage: judge.py <picture dir> <island x> <y> <w> <h>
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "darksync"))
from check import read_ppm  # noqa: E402

# The Settings window covers x 20..1200 of 1280x800: a strip of the side list below its last entry, no text in it.
WINDOW = (40, 560, 150, 120)
# Without glass that strip is --solid of dark.fss (#1a2740 to #0f1727) under the side list's wash: these are its bounds
# per channel, with room for the dithering of the gradient. Anything shining through leaves them.
SOLID_SIDE = ((9, 30), (17, 40), (30, 66))
MIN_CHANGE = 4.0
SAME = 1.0
STRONGER = 1.25


def difference(first, second, rect):
    width, _, a = first
    _, _, b = second
    x0, y0, w, h = rect
    total = 0
    for y in range(y0, y0 + h):
        row = (y * width + x0) * 3
        total += sum(abs(p - q) for p, q in zip(a[row:row + w * 3], b[row:row + w * 3]))
    return total / (w * h * 3)


def outside(picture, rect, bounds):
    width, _, px = picture
    x0, y0, w, h = rect
    spots = ((y * width + x) * 3 for y in range(y0, y0 + h) for x in range(x0, x0 + w))
    return sum(not all(low <= px[at + c] <= high for c, (low, high) in enumerate(bounds)) for at in spots)


def strip_mean(picture, x0, x1, y0, y1):
    width, _, px = picture
    row = [px[(y * width + x0) * 3:(y * width + x1) * 3] for y in range(y0, y1)]
    return [sum(sum(r[c::3]) for r in row) / ((x1 - x0) * (y1 - y0)) for c in range(3)]


def main():
    shots = {n: read_ppm(os.path.join(sys.argv[1], n + ".ppm")) for n in ("subtle", "strong", "off", "again", "clear")}
    x, y, w, h = (int(v) for v in sys.argv[2:6])
    # The first pixels below the upper rim of the island: above its icons.
    bar = (x + w // 5, y + 3, w * 3 // 5, 4)
    bad = 0

    def check(good, text):
        nonlocal bad
        bad += not good
        print(("OK   " if good else "FAIL ") + text)

    through = outside(shots["off"], WINDOW, SOLID_SIDE)
    check(through == 0, "window: off is opaque (%d pixels let the backdrop through)" % through)
    for name, rect in (("window", WINDOW), ("bar", bar)):
        subtle = difference(shots["subtle"], shots["off"], rect)
        strong = difference(shots["strong"], shots["off"], rect)
        step = difference(shots["strong"], shots["subtle"], rect)
        check(subtle >= MIN_CHANGE, "%s: subtle differs from off (%.1f)" % (name, subtle))
        check(step >= MIN_CHANGE, "%s: strong differs from subtle (%.1f)" % (name, step))
        check(strong >= subtle * STRONGER, "%s: strong shows more of the backdrop (%.1f, subtle %.1f)" % (name, strong, subtle))
        back = difference(shots["again"], shots["subtle"], rect)
        check(back <= SAME, "%s: back to subtle looks as before (%.1f)" % (name, back))
    on = strip_mean(shots["clear"], bar[0], bar[0] + bar[2], bar[1], bar[1] + bar[3])
    above = strip_mean(shots["clear"], bar[0], bar[0] + bar[2], y - 5, y - 1)
    seen = sum(abs(p - q) for p, q in zip(on, above)) / 3
    check(seen <= SAME * 3, "clear task bar shows the desktop itself (distance %.1f)" % seen)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
