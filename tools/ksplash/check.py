#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys
from PIL import Image

REF_HEIGHT = 1080
SPIN_HALF_REF = 16
DOT_RADIUS_REF = 3
PERMILLE = 1000
CHANGED_MIN = 20
DISTINCT_MIN = 3
PAIRS_MIN = 2
OUTSIDE_DIFF_MAX = 0


def unit(height, n):
    return max(1, n * height // REF_HEIGHT)


def box(width, height, permille):
    half = unit(height, SPIN_HALF_REF)
    pad = unit(height, DOT_RADIUS_REF) + 1
    cx = width // 2
    cy = height * permille // PERMILLE
    return cx - half - pad, cy - half - pad, cx + half + pad, cy + half + pad


def changed(a, b, region):
    crop_a = a.crop(region).tobytes()
    crop_b = b.crop(region).tobytes()
    return sum(1 for i in range(0, len(crop_a), 3) if crop_a[i:i + 3] != crop_b[i:i + 3])


def outside_changed(a, b, region):
    x0, y0, x1, y1 = region
    count = 0
    pa, pb = a.load(), b.load()
    for y in range(0, a.height, 4):
        for x in range(0, a.width, 4):
            if x0 <= x < x1 and y0 <= y < y1:
                continue
            if pa[x, y] != pb[x, y]:
                count += 1
    return count


def main(permille, paths):
    shots = [Image.open(p).convert("RGB") for p in paths]
    region = box(shots[0].width, shots[0].height, permille)
    diffs = [changed(a, b, region) for a, b in zip(shots, shots[1:])]
    distinct = len({s.crop(region).tobytes() for s in shots})
    outside = [outside_changed(a, b, region) for a, b in zip(shots, shots[1:])]
    print("box %s changed %s distinct %d outside %s" % (region, diffs, distinct, outside))
    moving = distinct >= DISTINCT_MIN and sum(1 for d in diffs if d >= CHANGED_MIN) >= PAIRS_MIN
    clean = all(o <= OUTSIDE_DIFF_MAX for o in outside)
    return moving, clean


if __name__ == "__main__":
    moving, clean = main(int(sys.argv[1]), sys.argv[2:])
    print("moving=%s clean=%s" % (moving, clean))
    sys.exit(0 if moving else 1)
