#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""titlebar_check.py <ppm> dark|light: the CSD title bar follows the theme tone and the caption buttons are flat Win11 squares.

Firefox derives its own bar colours from the GTK theme tone, so the bar is only checked for dark/light. The default
Firefox caption button is a lighter circle; a flat button leaves the bar colour at a point inside that circle.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "linuxapps"))
import csdcheck  # noqa: E402
from PIL import Image  # noqa: E402

# Empty strip left of the first tab: inside the bar, away from rounded corners and buttons.
BAR_PROBE = (12, 14)
DARK_MAX = 0x50
LIGHT_MIN = 0xA0
MAX_BUTTON_FROM_RIGHT = 60   # same geometry as csdsteps.sh
BUTTON_ROW_Y = 22
CIRCLE_PROBE = 6             # diagonal offset inside the round button of the default theme, outside its glyph
FLAT_TOLERANCE = 5


def main():
    img = Image.open(sys.argv[1]).convert("RGB")
    tone = sys.argv[2]
    box = csdcheck.bbox(img)
    if box is None:
        print("red no window in %s" % sys.argv[1])
        return 1
    bar = img.getpixel((box[0] + BAR_PROBE[0], box[1] + BAR_PROBE[1]))
    tone_ok = max(bar) <= DARK_MAX if tone == "dark" else min(bar) >= LIGHT_MIN
    cx, cy = box[2] - MAX_BUTTON_FROM_RIGHT, box[1] + BUTTON_ROW_Y
    inside = img.getpixel((cx - CIRCLE_PROBE, cy - CIRCLE_PROBE))
    flat = max(abs(inside[i] - bar[i]) for i in range(3)) <= FLAT_TOLERANCE
    problems = ([] if tone_ok else ["bar is %02x%02x%02x, not %s" % (*bar, tone)]) + ([] if flat else ["caption button not flat"])
    print("red " + ", ".join(problems) if problems else "green bar %02x%02x%02x is %s, caption buttons flat" % (*bar, tone))
    return 1 if problems else 0


sys.exit(main())
