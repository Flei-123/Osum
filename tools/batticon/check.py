#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges one tray battery shot: the fUi ds_symbol glyph for the state, its body on the field's mid-line,
# the mark above the body (bolt / plug / leaf) and the colours.
import os
import re
import sys

out, state, pct, scale = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
results = []
GRID = 24.0
# Glyph columns on the 24 grid: right of every mark, left of the nub, where only the body outline is.
BODY_X0, BODY_X1 = 17.0, 19.5
# Where the marks reach above the body: bolt/plug in the middle, leaf on the left.
MARK_COLUMNS = {"charging": (7.0, 16.0), "plugged": (7.0, 16.0), "low": (1.5, 11.0)}
# Minimum ink above the body per scale^2: the leaf tip clears the top by only 1.6 grid units (1 px at 16 px).
MARK_MIN = {"charging": 3, "plugged": 3, "low": 1}
# fUi battery glyph names per state (ds_symbol.battery_glyph); the discharging one by percent.
STATE_GLYPH = {"charging": "battery_charge", "plugged": "battery_plug", "low": "battery_saver"}


def say(good, msg):
    results.append(good)
    print(("  OK    " if good else "  FAIL  ") + msg)


def finish():
    print("RESULT ok=%d fail=%d" % (results.count(True), results.count(False)))
    sys.exit(1 if False in results else 0)


def glyph_ids():
    path = os.path.join(os.environ.get("FIRN_TOOLCHAIN", ""), "lib", "fui", "ds_icons_names.fi")
    return {n: int(i) for i, n in re.findall(r'if id == (\d+) \{ return "([^"]*)" \}', open(path).read())}


def discharging_glyph(p):
    if p <= 15:
        return "battery_0"
    if p <= 45:
        return "battery_3"
    if p <= 80:
        return "battery_6"
    return "battery_10"


def load_ppm(path):
    data = open(path, "rb").read()
    head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
    return int(head.group(1)), int(head.group(2)), data[head.end():]


serial = open(os.path.join(out, "serial.txt"), "rb").read().decode("latin1")
bar_part = serial[:serial.find("taskbar: click")] if "taskbar: click" in serial else serial
icon = re.findall(r"taskbar: icon field=bat id=(\d+) x=(\d+) y=(\d+) px=(\d+)", bar_part)
geom = re.findall(r"taskbar: geom edge=0 x=(\d+) y=(\d+) w=(\d+) h=(\d+)", bar_part)
field = re.findall(r"taskbar: field battery x=(\d+) y=(\d+) w=(\d+) h=(\d+)", bar_part)
say(bool(icon and geom and field), "the bar reports the battery symbol, its field and the bar geometry")
if not (icon and geom and field):
    finish()

icon_id, ix, iy, px = [int(v) for v in icon[-1]]
gy = int(geom[-1][1])
fy, fh = int(field[-1][1]), int(field[-1][3])
say(px == 16 * scale, "the symbol is drawn at %d px (16 x scale %d)" % (px, scale))
want = STATE_GLYPH.get(state) or discharging_glyph(pct)
say(icon_id == glyph_ids().get(want, -1), "the bar draws fUi glyph %s for %s (id %d)" % (want, state, icon_id))

width, height, data = load_ppm(os.path.join(out, "00-bar.ppm"))
x0, y0 = ix, gy + iy
unit = px / GRID


def pixel(x, y):
    i = (y * width + x) * 3
    return data[i], data[i + 1], data[i + 2]


bg = pixel(x0 - 3 * scale, y0)


def dist(c):
    return abs(c[0] - bg[0]) + abs(c[1] - bg[1]) + abs(c[2] - bg[2])


def is_green(c):
    return c[1] - c[0] >= 50 and c[1] - c[2] >= 30


def is_red(c):
    return c[0] - c[1] >= 60 and c[0] - c[2] >= 40


def col(g):
    return x0 + int(round(g * unit))


box = [(x, y, pixel(x, y)) for y in range(y0, y0 + px) for x in range(x0, x0 + px)]
ink = [(x, y) for x, y, c in box if dist(c) >= 150]
if not ink:
    say(False, "no ink in the symbol box")
    finish()
body = [y for x, y in ink if col(BODY_X0) <= x < col(BODY_X1)]
top, bottom = min(body or [y0]), max(body or [y0])
centre = (top + bottom + 1) / 2.0
field_centre = gy + fy + fh / 2.0
say(abs(centre - field_centre) <= 1.0, "battery body centre %.1f vs field centre %.1f (<= 1 px)" % (centre, field_centre))

green = sum(1 for _, _, c in box if is_green(c))
red = sum(1 for _, _, c in box if is_red(c))
say(green == 0, "no green (%d px)" % green)
if state == "low":
    say(red >= 20 * scale * scale, "low: the symbol is red (%d red px)" % red)
else:
    say(red == 0, "%s: no red (%d px)" % (state, red))

if state == "discharging":
    xs = [p[0] for p in ink]
    ink_w, ink_h = max(xs) - min(xs) + 1, bottom - top + 1
    say(ink_w >= 0.8 * px and ink_w >= 1.5 * ink_h, "a landscape battery: ink %dx%d in a %d px box" % (ink_w, ink_h, px))
else:
    lo, hi = MARK_COLUMNS[state]
    above = sum(1 for x, y in ink if y < top and col(lo) <= x < col(hi))
    say(above >= MARK_MIN[state] * scale * scale, "%s: the mark reaches above the battery top (%d px)" % (state, above))
finish()
