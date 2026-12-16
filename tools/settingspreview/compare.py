#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare a settingspreview picture with the same page taken in the QEMU guest (tools/settingsui).

    compare.py <preview.png> <qemu-picture> <out-prefix>

The QEMU frame holds the whole desktop; the preview is only the app window. The window is found by sliding the
preview over the frame (coarse grid first, then the exact offset). Prints the offset and these numbers over the window area:
  differing  share of pixels whose largest channel difference exceeds 24 (shown as text / edges / hover states)
  mean       mean absolute difference per channel (0..255)
  exact      share of pixels that are identical
Writes <out-prefix>-side.png (preview | QEMU crop) and <out-prefix>-diff.png (red = differing).
"""
import sys

import numpy as np
from PIL import Image

PIXEL_TOLERANCE = 24
COARSE_STEP = 4
SAMPLE = 3  # row/column stride when scoring candidate offsets


def load(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.int16)


def score(frame, prev, dx, dy):
    h, w = prev.shape[:2]
    crop = frame[dy:dy + h:SAMPLE, dx:dx + w:SAMPLE]
    return np.abs(crop - prev[::SAMPLE, ::SAMPLE]).mean()


def find_offset(frame, prev):
    fh, fw = frame.shape[:2]
    h, w = prev.shape[:2]
    best = (1e9, 0, 0)
    for dy in range(0, fh - h + 1, COARSE_STEP):
        for dx in range(0, fw - w + 1, COARSE_STEP):
            s = score(frame, prev, dx, dy)
            if s < best[0]:
                best = (s, dx, dy)
    _, bx, by = best
    for dy in range(max(0, by - COARSE_STEP), min(fh - h, by + COARSE_STEP) + 1):
        for dx in range(max(0, bx - COARSE_STEP), min(fw - w, bx + COARSE_STEP) + 1):
            s = score(frame, prev, dx, dy)
            if s < best[0]:
                best = (s, dx, dy)
    return best[1], best[2]


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    prev, frame = load(sys.argv[1]), load(sys.argv[2])
    h, w = prev.shape[:2]
    if frame.shape[0] < h or frame.shape[1] < w:
        raise SystemExit("compare: the QEMU frame is smaller than the preview")
    dx, dy = find_offset(frame, prev)
    crop = frame[dy:dy + h, dx:dx + w]
    delta = np.abs(crop - prev)
    differing = (delta.max(axis=2) > PIXEL_TOLERANCE).mean() * 100
    exact = (delta.max(axis=2) == 0).mean() * 100
    print("offset=%d,%d size=%dx%d differing=%.2f%% mean=%.2f exact=%.1f%%" % (dx, dy, w, h, differing, delta.mean(), exact))
    out = sys.argv[3]
    side = np.concatenate([prev, crop], axis=1).astype(np.uint8)
    Image.fromarray(side).save(out + "-side.png")
    mask = np.zeros((h, w, 3), dtype=np.uint8) + 255
    mask[delta.max(axis=2) > PIXEL_TOLERANCE] = (220, 30, 30)
    Image.fromarray(mask).save(out + "-diff.png")


if __name__ == "__main__":
    main()
