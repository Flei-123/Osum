# SPDX-License-Identifier: GPL-2.0-only
"""The wallpaper pane for frost_main and the judge of its result.

check.py cut <wallpaper> <out.bgra> <x> <y> <w> <h>     the pane of a 1920x1080 screen with that wallpaper
check.py judge <in.bgra> <out.bgra> <w> <h> <sigma> <saturation>   compare with a true Gaussian
"""
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

SCREEN = (1920, 1080)
MEAN_MAX = 1.0
INSIDE_MAX = 6
EDGE = 60  # at the rim the last cell stands for a whole block, a Gaussian repeats the last pixel


def cut(path, out, x, y, w, h):
    screen = Image.open(path).convert("RGB").resize(SCREEN, Image.LANCZOS)
    pane = np.asarray(screen.crop((x, y, x + w, y + h)))
    bgra = np.dstack([pane[..., ::-1], np.zeros(pane.shape[:2], np.uint8)])
    bgra.astype(np.uint8).tofile(out)


def load(path, w, h):
    return np.fromfile(path, np.uint8).reshape(h, w, 4)[..., :3].astype(float)


def judge(before, after, w, h, sigma, saturation):
    soft = np.dstack([gaussian_filter(load(before, w, h)[..., c], sigma, mode="nearest") for c in range(3)])
    luma = (soft[..., 2] * 54 + soft[..., 1] * 183 + soft[..., 0] * 19) / 256
    want = np.clip(luma[..., None] + (soft - luma[..., None]) * saturation / 256, 0, 255)
    off = np.abs(want - load(after, w, h))
    inside = off[EDGE:-EDGE, EDGE:-EDGE].max()
    good = off.mean() <= MEAN_MAX and inside <= INSIDE_MAX
    print(f"  {'OK   ' if good else 'FAIL '} a Gaussian of {sigma} px: mean {off.mean():.2f}, worst {inside:.0f} inside, {off.max():.0f} at the rim")
    return good


def main():
    if sys.argv[1] == "cut":
        cut(sys.argv[2], sys.argv[3], *map(int, sys.argv[4:8]))
        return 0
    return 0 if judge(sys.argv[2], sys.argv[3], *map(int, sys.argv[4:8])) else 1


sys.exit(main())
