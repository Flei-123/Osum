#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""usage: final_cmp.py <a.ppm> <b.ppm> -- exit 1 when two final screens differ outside the clock and the toasts."""
import sys

from PIL import Image, ImageChops

LIMIT = 512
TOAST_BOX = (220, 110)  # top right corner
CLOCK_BOX = (160, 80)  # bottom right corner


def masked(path):
    picture = Image.open(path).convert("RGB")
    width, height = picture.size
    picture.paste((0, 0, 0), (width - TOAST_BOX[0], 0, width, TOAST_BOX[1]))
    picture.paste((0, 0, 0), (width - CLOCK_BOX[0], height - CLOCK_BOX[1], width, height))
    return picture


def main():
    a, b = masked(sys.argv[1]), masked(sys.argv[2])
    if a.size != b.size:
        print("size differs")
        return 1
    bands = ImageChops.difference(a, b).split()
    worst = ImageChops.lighter(ImageChops.lighter(bands[0], bands[1]), bands[2])
    count = sum(worst.histogram()[1:])
    print("%d differing pixels, box %s" % (count, worst.getbbox()))
    return 1 if count > LIMIT else 0


if __name__ == "__main__":
    sys.exit(main())
