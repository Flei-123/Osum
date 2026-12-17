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
LIT_MIN = 20
SCENE_LIT_MIN_PERCENT = 20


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


def lit_bbox(img, region):
    """Bounding box of the lit pixels inside region (the eight dots), or None."""
    crop = img.crop(region)
    px = crop.load()
    xs, ys = [], []
    for y in range(crop.height):
        for x in range(crop.width):
            if max(px[x, y]) > LIT_MIN:
                xs.append(x)
                ys.append(y)
    if not xs:
        return None
    return min(xs), min(ys), max(xs), max(ys)


def same_layout(permille, loader_path, kernel_path):
    """Loader frame vs first kernel frame: same ring, nothing else touched (no clear, no jump)."""
    loader = Image.open(loader_path).convert("RGB")
    kernel = Image.open(kernel_path).convert("RGB")
    region = box(loader.width, loader.height, permille)
    ring_l, ring_k = lit_bbox(loader, region), lit_bbox(kernel, region)
    outside = outside_changed(loader, kernel, region)
    print("ring loader %s kernel %s outside %d" % (ring_l, ring_k, outside))
    return ring_l is not None and ring_l == ring_k and outside <= OUTSIDE_DIFF_MAX


def lit_percent(path):
    """Share of non-dark pixels: a kept loader scene is lit, a cleared screen is black."""
    img = Image.open(path).convert("RGB")
    px = img.load()
    total = img.width * img.height
    lit = sum(1 for y in range(0, img.height, 2) for x in range(0, img.width, 2) if max(px[x, y]) > LIT_MIN)
    return 100 * lit * 4 // total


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
    if sys.argv[1] == "lit":
        pct = lit_percent(sys.argv[2])
        print("lit=%d%%" % pct)
        sys.exit(0 if pct >= SCENE_LIT_MIN_PERCENT else 1)
    if sys.argv[1] == "layout":
        ok = same_layout(int(sys.argv[2]), sys.argv[3], sys.argv[4])
        print("layout=%s" % ok)
        sys.exit(0 if ok else 1)
    moving, clean = main(int(sys.argv[1]), sys.argv[2:])
    print("moving=%s clean=%s" % (moving, clean))
    sys.exit(0 if moving else 1)
