#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage:
    glascheck.py ecke <image.png> <x> <y> <k> [ol|or|ul|ur]      depth and smoothing of a window corner
    glascheck.py linien <image.png> <x> <y> <w> <h> [rand]       horizontal lines inside a card
    glascheck.py kachel <image.png> <x> <y> <w> <h> <r>          holes in a preview tile
    glascheck.py diff <a.png> <b.png>                            differing pixels of the task bar strip
"""
import math
import sys
from collections import Counter

from PIL import Image

def rechteck(im, x0, x1, y0, y1):
    w, h = im.size
    return [(x, y) for x in range(max(x0, 0), min(x1, w))
            for y in range(max(y0, 0), min(y1, h))]


def bar(im, height, x0, x1):
    w, h = im.size
    return rechteck(im, x0, x1, h - height + 6, h - 2)


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    cmd = argv[1]
    opt = {"hoehe": 28, "x0": 300, "x1": 1100, "slack": 2}
    rest = []
    for a in argv[2:]:
        if a.startswith("--"):
            k, _, v = a[2:].partition("=")
            opt[k] = int(v) if k in ("hoehe", "x0", "x1") else v
        else:
            rest.append(a)

    if cmd == "diff":
        a = Image.open(rest[0]).convert("RGB")
        b = Image.open(rest[1]).convert("RGB")
        pts = bar(a, opt["hoehe"], opt["x0"], opt["x1"])
        n = sum(1 for p in pts if a.getpixel(p) != b.getpixel(p))
        print("diff %d von %d" % (n, len(pts)))
        return 0

    im = Image.open(rest[0]).convert("RGB")

    if cmd == "linien":
        x, y, w, h = (int(v) for v in rest[1:5])
        rand = int(rest[5]) if len(rest) > 5 else 56
        x0, x1 = x + rand, x + w - rand
        if x1 - x0 < 20:
            print("lines=0 width=0 -- crop too narrow")
            return 0

        def gone(a, b):
            return max(abs(a[k] - b[k]) for k in range(3)) > 12

        n = 0
        for j in range(y + 3, y + h - 3):
            treffer = 0
            for i in range(x0, x1):
                p = im.getpixel((i, j))
                if gone(p, im.getpixel((i, j - 2))) \
                        and gone(p, im.getpixel((i, j + 2))):
                    treffer += 1
            if treffer * 10 >= (x1 - x0) * 9:
                n += 1
        print("linien=%d breite=%d" % (n, x1 - x0))
        return 0

    if cmd == "ecke":
        x, y, k = (int(v) for v in rest[1:4])
        wo = rest[4] if len(rest) > 4 else "ol"
        right = wo in ("or", "ur")
        bottom = wo in ("ul", "ur")

        def P(i, j):
            X = (x + k - 1 - i) if right else (x + i)
            Y = (y + k - 1 - j) if bottom else (y + j)
            return im.getpixel((X, Y))

        aussen = P(-6, k // 2)
        innen = P(k + 8, k - 1)

        def nah(a, b, tol=12):
            return max(abs(a[i] - b[i]) for i in range(3)) <= tol

        starts, weich = [], 0
        for j in range(k):
            for i in range(k + 8):
                p = P(i, j)
                if not nah(p, aussen):
                    starts.append(i)
                    if i > 0:
                        q = P(i - 1, j)
                        if not nah(q, aussen, 2) and not nah(q, innen, 2):
                            weich += 1
                    break
            else:
                starts.append(k + 8)
        tiefe = max(starts) - min(starts)
        print("ecke %s tiefe=%d weich=%d zeilen=%d"
              % (wo, tiefe, weich, len(starts)))
        return 0

    if cmd == "kachel":
        x, y, w, h, r = (int(v) for v in rest[1:6])
        reason = im.getpixel((x - 6, y + h // 2))

        def nah(a, b, tol=12):
            return max(abs(a[i] - b[i]) for i in range(3)) <= tol

        mitte = y + h // 2
        left = right = -1
        for i in range(-4, w + 5):
            if not nah(im.getpixel((x + i, mitte)), reason):
                if left < 0:
                    left = x + i
                right = x + i
        slack = int(opt.get("slack", 2))

        def ein(j):
            dy = r - (j + 0.5)
            if dy <= 0:
                return 0
            rest = r * r - dy * dy
            if rest < 0:
                return r
            e = int(math.ceil(r - 0.5 - math.sqrt(rest))) - slack
            return e if e > 0 else 0

        foreign = 0
        starts = []
        for j in range(h):
            d = min(j, h - 1 - j)
            e = ein(d) if 0 < j < h - 1 else 0
            for i in range(e):
                if not nah(im.getpixel((x + i, y + j)), reason):
                    foreign += 1
                if not nah(im.getpixel((x + w - 1 - i, y + j)), reason):
                    foreign += 1
            if j < r:
                s = 0
                while s < r + 8 and nah(im.getpixel((x + s, y + j)), reason):
                    s += 1
                starts.append(s)
        tiefe = (max(starts) - min(starts)) if starts else 0
        probe = [(x + i, y + j)
                 for j in range(r + 1, h - r - 1) for i in range(4, 8)]
        for j in (5, 6, 7, h - 8, h - 7, h - 6):
            for i in range(w // 3, w // 3 + 40):
                probe.append((x + i, y + j))
        innen = 0
        if probe:
            area = Counter(im.getpixel(p) for p in probe).most_common(1)[0][0]
            innen = sum(1 for p in probe if not nah(im.getpixel(p), area, 24))
        print("kachel links=%d rechts=%d fremd=%d innen=%d probe=%d tiefe=%d r=%d"
              % (left, right, foreign, innen, len(probe), tiefe, r))
        return 0

    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
