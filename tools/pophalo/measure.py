#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys

import numpy as np
from scipy import ndimage

RING_PX = 12
BRIGHTER_TOLERANCE = 3
DARKEN_FLOOR_RATIO = 0.78
DARKEN_SLACK = 4
MERGE_ITERATIONS = 3
PLATE_PT = 10
SHADOW_SCAN_PT = 30
TEXTURE_LUM = 40
OPAQUE_RATIO = 0.45


def read_ppm(path):
    data = open(path, "rb").read()
    pos = 0
    tokens = []
    while len(tokens) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        start = pos
        while not data[pos:pos + 1].isspace():
            pos += 1
        tokens.append(data[start:pos])
    pos += 1
    w, h = int(tokens[1]), int(tokens[2])
    return np.frombuffer(data[pos:pos + w * h * 3], dtype=np.uint8).reshape(h, w, 3).astype(np.int32)


def popup_box(base, shot):
    changed = np.abs(shot - base).sum(axis=2) > 0
    labels, count = ndimage.label(ndimage.binary_dilation(changed, iterations=MERGE_ITERATIONS))
    if count == 0:
        return None
    sizes = ndimage.sum(changed, labels, range(1, count + 1))
    ys, xs = np.nonzero(changed & (labels == int(np.argmax(sizes)) + 1))
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def ring_violations(base, shot, box, scale):
    x0, y0, x1, y1 = box
    ring_w = RING_PX * scale
    ring = np.zeros(base.shape[:2], bool)
    ring[max(0, y0 - ring_w):y1 + ring_w, max(0, x0 - ring_w):x1 + ring_w] = True
    ring[y0:y1, x0:x1] = False
    lum_base = base.sum(axis=2) / 3.0
    lum_shot = shot.sum(axis=2) / 3.0
    brighter = ring & (lum_shot > lum_base + BRIGHTER_TOLERANCE)
    too_dark = ring & (lum_shot < lum_base * DARKEN_FLOOR_RATIO - DARKEN_SLACK)
    return int(brighter.sum()), int(too_dark.sum())


def with_plate(shot, box, scale):
    out = shot.copy()
    x0, y0, x1, y1 = box
    m = PLATE_PT * scale
    colour = shot[y0 + (y1 - y0) // 2, x0]
    out[max(0, y0 - m):y1 + m, max(0, x0 - m):x1 + m] = colour
    out[y0:y1, x0:x1] = shot[y0:y1, x0:x1]
    return out, (max(0, x0 - m), max(0, y0 - m), x1 + m, y1 + m)


def shadow_profile(base, shot, box, scale):
    x0, y0, x1, y1 = box
    ring_w = SHADOW_SCAN_PT * scale
    ring = np.zeros(base.shape[:2], bool)
    ring[max(0, y0 - ring_w):y1 + ring_w, max(0, x0 - ring_w):x1 + ring_w] = True
    ring[y0:y1, x0:x1] = False
    lum_base = base.sum(axis=2) / 3.0
    lum_shot = shot.sum(axis=2) / 3.0
    changed = ring & (np.abs(shot - base).sum(axis=2) > 0)
    brighter = int((ring & (lum_shot > lum_base + BRIGHTER_TOLERANCE)).sum())
    textured = ring & (lum_base > TEXTURE_LUM)
    ratio = np.where(textured, lum_shot / np.maximum(lum_base, 1.0), 1.0)
    opaque = int((ratio < OPAQUE_RATIO).sum())
    reach = 0
    if changed.any():
        ys, xs = np.nonzero(changed)
        reach = int(max(x0 - xs.min(), xs.max() + 1 - x1, y0 - ys.min(), ys.max() + 1 - y1, 0))
    return int(changed.sum()), reach, brighter, opaque


def measure(base_path, shot_path, scale, mutate):
    base = read_ppm(base_path)
    shot = read_ppm(shot_path)
    box = popup_box(base, shot)
    if box is None:
        return None
    if mutate:
        shot, box = with_plate(shot, box, scale)
    brighter, too_dark = ring_violations(base, shot, box, scale)
    return box, brighter, too_dark, shadow_profile(base, shot, box, scale)


if __name__ == "__main__":
    base, shot, scale = sys.argv[1], sys.argv[2], int(sys.argv[3])
    r = measure(base, shot, scale, "--plate" in sys.argv)
    if r is None:
        print("box=0,0,0,0 brighter=0 too_dark=0 shadow=0 reach=0 sbright=0 opaque=0")
    else:
        print("box=%d,%d,%d,%d brighter=%d too_dark=%d shadow=%d reach=%d sbright=%d opaque=%d" % (*r[0], r[1], r[2], *r[3]))
