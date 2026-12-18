#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""barheight_check.py <ppm> [scale percent]: the Firefox tab strip is as high as the native title bar (+-1 px).

Native height = frame tokens from the window manager (nativetokens.py) times the UI scale. The strip height is
measured at the right window edge, where only the bar tone is drawn (the caption buttons are transparent at rest).
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "linuxapps"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import csdcheck  # noqa: E402
import nativetokens  # noqa: E402
from PIL import Image  # noqa: E402

TOLERANCE_PX = 1
PROBE_INSET = 3        # columns left of the right window edge: clear of the rounded corner and the glyphs
FIRST_ROW = 12         # skip the corner rounding at the top
STEP = 12              # grey-level step that marks the end of the bar tone


def measured_height(img, box):
    x = box[2] - PROBE_INSET
    top = img.getpixel((x, box[1] + FIRST_ROW))
    for y in range(box[1] + FIRST_ROW, img.size[1]):
        pixel = img.getpixel((x, y))
        if max(abs(pixel[i] - top[i]) for i in range(3)) > STEP:
            return y - box[1]
    return None


def main():
    img = Image.open(sys.argv[1]).convert("RGB")
    scale = int(sys.argv[2]) if len(sys.argv) > 2 else 100
    box = csdcheck.bbox(img)
    if box is None:
        print("red no window in %s" % sys.argv[1])
        return 1
    want = nativetokens.native_metrics()["bar_height"] * scale // 100
    got = measured_height(img, box)
    if got is not None and abs(got - want) <= TOLERANCE_PX:
        print("green bar height %d px, native %d px at %d%%" % (got, want, scale))
        return 0
    print("red bar height %s px, native %d px at %d%%" % (got, want, scale))
    return 1


sys.exit(main())
