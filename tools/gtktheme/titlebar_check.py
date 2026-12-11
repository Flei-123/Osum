#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""titlebar_check.py <ppm> dark|light: the CSD title bar follows the GTK theme tone.

Firefox derives its own bar colours from the theme tone, so only dark/light is checked, not an exact colour.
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


def main():
    img = Image.open(sys.argv[1]).convert("RGB")
    tone = sys.argv[2]
    box = csdcheck.bbox(img)
    if box is None:
        print("red no window in %s" % sys.argv[1])
        return 1
    bar = img.getpixel((box[0] + BAR_PROBE[0], box[1] + BAR_PROBE[1]))
    tone_ok = max(bar) <= DARK_MAX if tone == "dark" else min(bar) >= LIGHT_MIN
    if tone_ok:
        print("green bar %02x%02x%02x is %s" % (*bar, tone))
    else:
        print("red bar is %02x%02x%02x, not %s" % (*bar, tone))
    return 0 if tone_ok else 1


sys.exit(main())
