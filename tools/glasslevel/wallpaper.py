#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""usage: wallpaper.py <out.png>: broad stripes in strong colours; a blur keeps them apart, an opaque surface hides them."""
import sys

from PIL import Image

STRIPE = 160
COLOURS = [(235, 235, 235), (200, 60, 40), (30, 30, 30), (40, 120, 220)]

picture = Image.new("RGB", (1280, 800))
for x in range(0, 1280, STRIPE):
    picture.paste(COLOURS[x // STRIPE % len(COLOURS)], (x, 0, x + STRIPE, 800))
picture.save(sys.argv[1])
