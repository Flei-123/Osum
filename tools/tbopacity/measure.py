#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Mean absolute colour distance between an empty strip of the task bar and the desktop strip right above it.

usage: measure.py <shot.ppm> <island_x> <island_y> <island_w> <island_h>
The bar strip is 4..8 px below the bar's top edge (clear of the border line and of the centred icons), the desktop
strip 10..6 px above it; both span the middle 40 % of the bar width, where no pin or tray field sits.
A fully transparent bar gives about 0, an opaque one the full distance to the bar colour.
"""
import sys


def load(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], data[at + 1:]


def strip_mean(width, pix, x0, x1, y0, y1):
    total, n = [0, 0, 0], 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            o = (y * width + x) * 3
            for c in range(3):
                total[c] += pix[o + c]
            n += 1
    return [t / n for t in total]


def main():
    width, pix = load(sys.argv[1])
    bx, by, bw, bh = (int(v) for v in sys.argv[2:6])
    x0, x1 = bx + bw * 3 // 10, bx + bw * 7 // 10
    bar = strip_mean(width, pix, x0, x1, by + 4, by + 8)
    desk = strip_mean(width, pix, x0, x1, by - 10, by - 6)
    print("%.1f" % (sum(abs(a - b) for a, b in zip(bar, desk)) / 3))


main()
