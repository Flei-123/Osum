#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Where the caret of the password field stands: caret.py <picture> <serial log>.

Prints "inside x=<n> left|middle|right" or "none". The caret is the one-pixel column that is taller than any letter.
"""
import re
import sys

from PIL import Image

PASSWORD_ID = 7
CARET_MIN_ROWS = 15
CONTRAST = 60
EDGE = 4


def field_rect(log):
    text = open(log, "rb").read().decode("latin1")
    found = re.findall(r"glogin: rect id=%d kind=4 x=(\d+) y=(\d+) w=(\d+) h=(\d+)" % PASSWORD_ID, text)
    return tuple(map(int, found[-1]))


def is_caret(px, x, rows, ground):
    run = best = 0
    for y in rows:
        run = run + 1 if abs(sum(px[x, y]) - ground) > CONTRAST else 0
        best = max(best, run)
    return best >= CARET_MIN_ROWS


def main():
    px = Image.open(sys.argv[1]).convert("RGB").load()
    x0, y0, w, h = field_rect(sys.argv[2])
    rows = range(y0 + EDGE, y0 + h - EDGE)
    ground = sum(px[x0 + EDGE, y0 + h // 2])
    inside = [x for x in range(x0 + EDGE, x0 + w - EDGE) if is_caret(px, x, rows, ground)]
    if not inside:
        print("none")
        return
    x = inside[0] - x0
    side = "left" if x < w / 4 else "right" if x > w * 3 / 4 else "middle"
    print("inside x=%d %s" % (x, side))


main()
