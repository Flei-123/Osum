#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judges one tray battery shot: the shared fUi battery cell, on the field's mid-line, with the charge
colour of its state (green while charging or on mains, red when nearly empty, none otherwise)."""
import os
import re
import sys

out, state, pct, scale = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
results = []
GRID = 24.0
# The cell is this wide on a grid 24 high, centred on the symbol square.
CELL_WIDTH = 41.0
LOW_CHARGE = 15


def say(good, msg):
    results.append(good)
    print(("  OK    " if good else "  FAIL  ") + msg)


def finish():
    print("RESULT ok=%d fail=%d" % (results.count(True), results.count(False)))
    sys.exit(1 if False in results else 0)


def load_ppm(path):
    data = open(path, "rb").read()
    head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
    return int(head.group(1)), data[head.end():]


def is_green(c):
    return c[1] - c[0] >= 50 and c[1] - c[2] >= 30


def is_red(c):
    return c[0] - c[1] >= 60 and c[0] - c[2] >= 40


serial = open(os.path.join(out, "serial.txt"), "rb").read().decode("latin1")
bar_part = serial[:serial.find("taskbar: click")] if "taskbar: click" in serial else serial
icon = re.findall(r"taskbar: icon field=bat id=(\d+) x=(\d+) y=(\d+) px=(\d+)", bar_part)
geom = re.findall(r"taskbar: geom edge=0 x=(\d+) y=(\d+) w=(\d+) h=(\d+)", bar_part)
field = re.findall(r"taskbar: field battery x=(\d+) y=(\d+) w=(\d+) h=(\d+)", bar_part)
say(bool(icon and geom and field), "the bar reports the battery symbol, its field and the bar geometry")
if not (icon and geom and field):
    finish()

_, ix, iy, px = [int(v) for v in icon[-1]]
gy = int(geom[-1][1])
fy, fh = int(field[-1][1]), int(field[-1][3])
width, data = load_ppm(os.path.join(out, "00-bar.ppm"))
x0 = int(ix + px / 2.0 - px * CELL_WIDTH / GRID / 2.0)
x1 = int(x0 + px * CELL_WIDTH / GRID + 0.999)
y0 = gy + iy


def pixel(x, y):
    i = (y * width + x) * 3
    return data[i], data[i + 1], data[i + 2]


bg = pixel(x0 - scale, y0)
box = [(x, y, pixel(x, y)) for y in range(y0, y0 + px) for x in range(x0, x1)]
ink = [(x, y) for x, y, c in box if sum(abs(a - b) for a, b in zip(c, bg)) >= 90]
if not ink:
    say(False, "no ink in the symbol box")
    finish()
xs, ys = [p[0] for p in ink], [p[1] for p in ink]
ink_w, ink_h = max(xs) - min(xs) + 1, max(ys) - min(ys) + 1
say(ink_w >= 1.5 * ink_h, "a landscape cell: ink %dx%d" % (ink_w, ink_h))
centre = (min(ys) + max(ys) + 1) / 2.0
field_centre = gy + fy + fh / 2.0
say(abs(centre - field_centre) <= scale, "cell centre %.1f vs field centre %.1f" % (centre, field_centre))

green = sum(1 for _, _, c in box if is_green(c))
red = sum(1 for _, _, c in box if is_red(c))
if state in ("charging", "plugged"):
    say(green >= 8 * scale * scale, "%s: green charge fill (%d px)" % (state, green))
    say(red == 0, "%s: no red (%d px)" % (state, red))
else:
    say(green == 0, "%s: no green (%d px)" % (state, green))
    low = pct <= LOW_CHARGE
    say((red > 0) == low, "%s at %d %%: red only when nearly empty (%d red px)" % (state, pct, red))
finish()
