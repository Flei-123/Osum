#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Counter-proof of the search field claims (the field is painted by the fUi library, so no source mutant exists): copy the
photos of a good run and add what the Boss finding showed -- a square outline on hover and an accent line running past the
rounded corner on focus. flatcheck.py must then fail `field-ink` and `field-focus`.

usage: flatmutate.py <good run dir> <out dir> <scale>
"""
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python -I does not add the script directory

import flatcheck as fc  # noqa: E402
import measure as m  # noqa: E402

BORDER = (120, 120, 120)
ACCENT = (214, 64, 69)


def put(pic, x, y, colour):
    i = (y * pic.w + x) * 3
    pic.px = pic.px[:i] + bytes(colour) + pic.px[i + 3:]


def save(pic, path):
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (pic.w, pic.h) + bytes(pic.px))


def main():
    src, dst, scale = sys.argv[1], sys.argv[2], float(sys.argv[3])
    os.makedirs(dst, exist_ok=True)
    for name in os.listdir(src):
        if name.endswith(".ppm") or name == "serial.txt":
            shutil.copy(os.path.join(src, name), dst)
    box = fc.read_boxes(os.path.join(src, "serial.txt"), scale)[fc.FIELD]
    hover = m.Pic(os.path.join(dst, "sehover.ppm"))
    for k in range(-2, 3):                   # a square outline: a border line that leaves the rounded shape at the corner
        put(hover, box.x0 + k, box.y0, BORDER)
        put(hover, box.x0 - 1, box.y0 + 1 + k + 2, BORDER)
    save(hover, os.path.join(dst, "sehover.ppm"))
    focus = m.Pic(os.path.join(dst, "sefocus.ppm"))
    for x in range(box.x0 - 2, box.x0 + box.radius + 3):   # the accent line runs out into the corner, past the arc
        put(focus, x, box.y1, ACCENT)
        put(focus, x, box.y1 - 1, ACCENT)
    save(focus, os.path.join(dst, "sefocus.ppm"))


main()
