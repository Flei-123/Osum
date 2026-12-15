#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Flicker verdict for tools/fxflick: per screendump burst, count Firefox-window pixels that FLICKER.

A pixel flickers when it leaves a value and later comes back to it inside one burst (A -> B -> A). A legit change
(start menu sliding in, title bar turning inactive) only moves forward, so it never counts. Small blinking things
(the search caret, the pointer sprite during the fast move) stay far below LIMIT_PX; a window that flashes its old
or an empty frame for one composed frame covers a large area.

    judge.py <outdir>     (reads fxflick.txt for the window box and <burst>-NN.ppm)
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

BURSTS = ("rest", "win", "still", "move", "movetab")
# Caret (~2x20 px) and pointer sprite at two places (~2x16x24 px) fit easily; a flashed window does not.
LIMIT_PX = 4000


def window_box(out):
    with open(os.path.join(out, "fxflick.txt")) as f:
        for line in f:
            parts = line.split()
            if parts[:2] == ["fxflick:", "box"] and len(parts) == 6:
                return tuple(int(v) for v in parts[2:])
    raise SystemExit("fxflick: no window box in fxflick.txt")


def frames(out, burst, box):
    x0, y0, x1, y1 = box
    paths = sorted(glob.glob(os.path.join(out, burst + "-*.ppm")))
    crops = []
    for p in paths:
        try:
            img = np.asarray(Image.open(p).convert("RGB"), dtype=np.uint32)
        except OSError:
            continue  # a dump cut short by the monitor; the others still carry the verdict
        crops.append((img[y0:y1, x0:x1, 0] << 16) | (img[y0:y1, x0:x1, 1] << 8) | img[y0:y1, x0:x1, 2])
    return crops


def flicker_pixels(crops):
    """Pixels whose value at some frame equals an earlier value they had already left."""
    if len(crops) < 3:
        return 0
    flick = np.zeros(crops[0].shape, dtype=bool)
    left = np.zeros(crops[0].shape, dtype=bool)
    for k in range(1, len(crops)):
        changed = crops[k] != crops[k - 1]
        for j in range(0, k - 1):
            flick |= left & changed & (crops[k] == crops[j])
        left |= changed
    return int(flick.sum())


def main():
    out = sys.argv[1]
    box = window_box(out)
    bad = 0
    for burst in BURSTS:
        crops = frames(out, burst, box)
        n = flicker_pixels(crops)
        verdict = "ok" if len(crops) >= 3 and n <= LIMIT_PX else "FLICKER"
        if verdict != "ok":
            bad += 1
        print(f"fxflick: {burst} frames={len(crops)} flicker_px={n} limit={LIMIT_PX} {verdict}")
    print(f"FXFLICK: {len(BURSTS) - bad} passed, {bad} failed")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
