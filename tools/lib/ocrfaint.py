#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Makes faint labels readable for Tesseract (greyed text, dark text on a pale button)."""
from PIL import ImageChops, ImageFilter, ImageOps

# How far a pixel lies below its surroundings, amplified: independent of how pale the whole area is.
RADIUS = 18
GAIN = 8


def brought_out(image):
    grey = image.convert("L")
    below = ImageChops.subtract(grey.filter(ImageFilter.BoxBlur(RADIUS)), grey)
    return ImageOps.invert(below.point(lambda level: min(255, level * GAIN)))
