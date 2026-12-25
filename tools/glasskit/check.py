#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel claims on the host sheet of the glass parts: check.py <sheet.png>."""
import sys

from PIL import Image

GROUND = (2, 2)
CARD = (100, 60)
HOT_CARD = (320, 60)
SELECTED = (200, 118)
SELECT_BAR = (21, 118)
FACE_LEFT = (30, 168)
FACE_RIGHT = (120, 168)
FILLED = (60, 213)
UNFILLED = (300, 213)
FULL_END = (410, 233)
EMPTY_METER = (60, 253)
MIN_CONTRAST = 12


def differ(a, b, least=MIN_CONTRAST):
    return sum(abs(x - y) for x, y in zip(a, b)) >= least


def main(path):
    image = Image.open(path).convert("RGB")
    px = image.getpixel
    claims = {
        "a card lifts off the ground": differ(px(CARD), px(GROUND)),
        "the hot card is brighter than the resting one": differ(px(HOT_CARD), px(CARD), 6),
        "a selected row is marked": differ(px(SELECTED), px(GROUND), 30),
        "its accent bar stands out": differ(px(SELECT_BAR), px(SELECTED), 60),
        "the accent face runs from blue to teal": differ(px(FACE_LEFT), px(FACE_RIGHT), 30),
        "the meter is filled to its level": differ(px(FILLED), px(UNFILLED), 60),
        "a full meter reaches its end": differ(px(FULL_END), px(UNFILLED), 60),
        "an empty meter shows only the track": not differ(px(EMPTY_METER), px(UNFILLED)),
    }
    for name, held in claims.items():
        print(("  OK    " if held else "  FAIL  ") + name)
    return 0 if all(claims.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
