#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Measure how sharp a wallpaper file looks on a screen of a given size.

    measure.py <file> <screen_w> <screen_h>

Prints one line: file, source size, enlargement factor of the "cover" fit, and the Laplacian variance of the picture as
the desktop shows it (bilinear enlargement, like kernel/user/uikit/uiwallpaper.fi). Higher = sharper. Files: OSYM, PNG, JPEG.
"""
import struct
import sys

import numpy as np
from PIL import Image

OSYM_MAGIC = b"OSYM"
OSYM_HEADER = 12


def load(path):
    data = open(path, "rb").read()
    if data[:4] == OSYM_MAGIC:
        w, h = struct.unpack("<II", data[4:OSYM_HEADER])
        bgra = np.frombuffer(data, np.uint8, w * h * 4, OSYM_HEADER).reshape(h, w, 4)
        return Image.fromarray(bgra[:, :, 2::-1].copy(), "RGB")
    return Image.open(path).convert("RGB")


def cover_fit(img, sw, sh):
    """The desktop picture: the source rectangle that covers the screen, resized bilinearly to the screen."""
    step = min(img.width / sw, img.height / sh)
    cw, ch = sw * step, sh * step
    x0, y0 = (img.width - cw) / 2, (img.height - ch) / 2
    return img.resize((sw, sh), Image.BILINEAR, box=(x0, y0, x0 + cw, y0 + ch)), step


def laplacian_variance(img):
    g = np.asarray(img.convert("L"), dtype=np.float64)
    lap = g[:-2, 1:-1] + g[2:, 1:-1] + g[1:-1, :-2] + g[1:-1, 2:] - 4.0 * g[1:-1, 1:-1]
    return float(lap.var())


def main():
    path, sw, sh = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    img = load(path)
    shown, step = cover_fit(img, sw, sh)
    print("%s %dx%d enlarge=%.2fx lapvar=%.3f" % (path, img.width, img.height, 1.0 / step, laplacian_variance(shown)))


if __name__ == "__main__":
    main()
