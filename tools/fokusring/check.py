#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Editor text field focus look: ring only after keyboard navigation, never a coloured pixel peeking out at the corners.

usage: check.py <mouse.ppm> <keyboard.ppm> <probe_x> <probe_y>
The probe point lies inside the text area, clear of the mouse pointer (the click was ~100 px above it).
The field box is measured from the pictures: the fill colour under the probe point is followed to the right and down
(down along the column next to the right border, which carries no highlight band). Verdicts, one line each:
  mouse:    no coloured pixel in the two right corner squares and none on the top edge (focus-visible = keyboard only)
  keyboard: a coloured ring runs along most of the top edge
A generic list ring with a smaller radius than the field plate used to leave coloured pixels at the corners at 150 %.
Exit status 1 on any FAIL.
"""
import sys

SATURATION_MIN = 80       # max(r,g,b) - min(r,g,b): grey UI and white text stay below, the accent is far above
EDGE_COVER_MIN = 60       # percent of the top edge that must be coloured in the keyboard picture
CORNER_SPAN_PX = 14       # corner square, centred on the field corner
EDGE_BAND_PX = 6          # rows above/below the box edge that belong to the ring


def read_ppm(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], fields[1], data[at + 1:]


class Pic:
    def __init__(self, path):
        self.w, self.h, self.px = read_ppm(path)

    def at(self, x, y):
        i = (y * self.w + x) * 3
        return tuple(self.px[i:i + 3])

    def coloured(self, x, y):
        r, g, b = self.at(x, y)
        return max(r, g, b) - min(r, g, b) >= SATURATION_MIN


def field_box(pic, cx, cy):
    """Right edge and top/bottom of the field fill, measured along the click row and the right-border column."""
    fill = pic.at(cx, cy)
    x1 = cx
    while x1 + 1 < pic.w and pic.at(x1 + 1, cy) == fill:
        x1 += 1
    y0 = y1 = cy
    while y0 > 0 and pic.at(x1 - 3, y0 - 1) == fill:
        y0 -= 1
    while y1 + 1 < pic.h and pic.at(x1 - 3, y1 + 1) == fill:
        y1 += 1
    return x1, y0, y1


def corner_hits(pic, x, y):
    return sum(1 for yy in range(y - CORNER_SPAN_PX, y + CORNER_SPAN_PX)
               for xx in range(x - CORNER_SPAN_PX, x + CORNER_SPAN_PX) if pic.coloured(xx, yy))


def top_edge_cover(pic, x1, y0):
    width = 120
    rows = range(y0 - EDGE_BAND_PX, y0 + 1)
    hit = sum(1 for xx in range(x1 - width, x1 - 10) if any(pic.coloured(xx, yy) for yy in rows))
    return hit * 100 // (width - 10)


def main():
    mouse, keyboard = Pic(sys.argv[1]), Pic(sys.argv[2])
    cx, cy = int(sys.argv[3]), int(sys.argv[4])
    bad = 0
    for name, pic in (("mouse", mouse), ("keyboard", keyboard)):
        x1, y0, y1 = field_box(pic, cx, cy)
        corners = corner_hits(pic, x1 + 1, y0) + corner_hits(pic, x1 + 1, y1)
        cover = top_edge_cover(pic, x1, y0)
        print(f"{name}: box right={x1} top={y0} bottom={y1} corner_px={corners} top_edge_cover={cover}%")
        if name == "mouse":
            ok = corners == 0 and cover == 0
            print(("OK   " if ok else "FAIL ") + "mouse click: no focus ring, no coloured corner pixel")
        else:
            ok = cover >= EDGE_COVER_MIN
            print(("OK   " if ok else "FAIL ") + "keyboard navigation: the accent ring runs along the top edge")
        bad += 0 if ok else 1
    return 1 if bad else 0


sys.exit(main())
