#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""titlebar_pixel.py <ppm> <hex>: the CSD title bar of the Firefox window must carry the GTK theme's headerbar colour."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "linuxapps"))
import csdcheck  # noqa: E402
from PIL import Image  # noqa: E402

TOLERANCE = 6
# Empty strip left of the first tab: inside the bar, away from rounded corners and buttons.
PROBE_X = 12
PROBE_Y = 14


def main():
    img = Image.open(sys.argv[1]).convert("RGB")
    want = tuple(int(sys.argv[2][i:i + 2], 16) for i in (0, 2, 4))
    box = csdcheck.bbox(img)
    if box is None:
        print("red no window in %s" % sys.argv[1])
        return 1
    got = img.getpixel((box[0] + PROBE_X, box[1] + PROBE_Y))
    ok = max(abs(got[i] - want[i]) for i in range(3)) <= TOLERANCE
    print("%s title bar pixel %s, theme wants %s" % ("green" if ok else "red", "%02x%02x%02x" % got, sys.argv[2]))
    return 0 if ok else 1


sys.exit(main())
