#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Make the wallpaper files the device gate boots with.

    mkcases.py <repo_root> <out_dir>

  old480.osym  the shipped picture at 480x270, raw B G R A: how the default wallpaper once was shipped (the blurry baseline)
  dots4k.png   3840x2160 mid grey with a white dot on every 4th pixel in both directions: bigger than any test screen, so
               the loader must shrink it, and a sampling (not averaging) filter shows the dots as a hard speckle
"""
import os
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure  # noqa: E402

OLD_SIZE = (480, 270)
DOTS_SIZE = (3840, 2160)
DOT_PITCH = 4
GREY = 128


def write_old480(root, out):
    small = measure.load(os.path.join(root, "assets/wallpapers/lake.jpg")).resize(OLD_SIZE, Image.BOX)
    rgb = np.asarray(small)
    bgra = np.dstack([rgb[:, :, 2], rgb[:, :, 1], rgb[:, :, 0], np.full(rgb.shape[:2], 255, np.uint8)])
    with open(os.path.join(out, "old480.osym"), "wb") as f:
        f.write(b"OSYM" + struct.pack("<II", *OLD_SIZE) + bgra.tobytes())


def write_dots(out):
    w, h = DOTS_SIZE
    px = np.full((h, w), GREY, np.uint8)
    px[::DOT_PITCH, ::DOT_PITCH] = 255
    Image.fromarray(px, "L").convert("RGB").save(os.path.join(out, "dots4k.png"), optimize=True)


if __name__ == "__main__":
    write_old480(sys.argv[1], sys.argv[2])
    write_dots(sys.argv[2])
