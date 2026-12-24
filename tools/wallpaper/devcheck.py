#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judge one booted desktop of the wallpaper gate.

    devcheck.py <case> <serial.txt> <desktop.ppm> [repo_root]

Prints `<case>: key=value ...` lines the gate compares and exits 1 when the case's own bounds are broken.
Cases: shipped (the default wallpaper), old480 (the blurry baseline, must LOOK blurrier), dots (shrink must average), recipe (aurora.wall).
The window looked at is the left 600 x 760 pixels of the 1280x800 desktop: no widgets, no mouse cursor, no taskbar.
"""
import os
import re
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure  # noqa: E402

REGION = (0, 0, 600, 760)
SCREEN = (1280, 800)
EXPECTED_IMAGE = {"shipped": (1423, 800), "old480": (480, 270), "dots": (1423, 800), "recipe": (960, 540)}
SHIPPED_WALLPAPER = "assets/wallpapers/lake.jpg"
SHIPPED_MAX_MAE = 2.0  # device picture against the same cover fit computed here
SHIPPED_MIN_LAPVAR = 50.0
DOTS_MAX_STD = 16.0  # averaging gives about 9, picking pixels about 31
DOTS_MEAN = (130.0, 142.0)  # 128 + 127 / 16 for the dot density
FLAT_MAX_LAPVAR = 400.0


def image_size(serial):
    m = re.search(rb"desktop: image w=(\d+) h=(\d+)", open(serial, "rb").read())
    return (int(m.group(1)), int(m.group(2))) if m else None


def main():
    case, serial, ppm = sys.argv[1:4]
    root = sys.argv[4] if len(sys.argv) > 4 else "."
    shot = Image.open(ppm).convert("RGB")
    size = image_size(serial)
    region = shot.crop(REGION)
    lap = measure.laplacian_variance(region)
    grey = np.asarray(region.convert("L"), dtype=np.float64)
    print("%s: image=%s lapvar=%.2f std=%.2f mean=%.2f" % (case, "none" if size is None else "%dx%d" % size, lap, grey.std(), grey.mean()))
    bad = []
    if size != EXPECTED_IMAGE[case]:
        bad.append("loaded picture is %s, expected %dx%d" % (size, *EXPECTED_IMAGE[case]))
    if case == "shipped":
        want, _ = measure.cover_fit(measure.load(os.path.join(root, SHIPPED_WALLPAPER)), *SCREEN)
        mae = float(np.abs(np.asarray(region, dtype=np.float64) - np.asarray(want.crop(REGION), dtype=np.float64)).mean())
        print("%s: mae_vs_reference=%.2f" % (case, mae))
        if mae > SHIPPED_MAX_MAE:
            bad.append("device picture differs from the reference fit by %.2f (max %.1f)" % (mae, SHIPPED_MAX_MAE))
        if lap < SHIPPED_MIN_LAPVAR:
            bad.append("laplacian variance %.1f below %.1f" % (lap, SHIPPED_MIN_LAPVAR))
    if case == "dots" and not (grey.std() < DOTS_MAX_STD and DOTS_MEAN[0] < grey.mean() < DOTS_MEAN[1]):
        bad.append("shrink does not average: std %.1f (max %.1f), mean %.1f" % (grey.std(), DOTS_MAX_STD, grey.mean()))
    for b in bad:
        print("%s: FAIL %s" % (case, b))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
