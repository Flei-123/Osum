#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys
from collections import Counter

from PIL import Image

LEVEL_MAX = 4
FAN_PARTS = 4          # centre dot + three arcs
MIN_FAN_WIDTH_PCT = 70
INK_DISTANCE = 90
# A 1 px gap between two 2 px arcs keeps about a quarter of the ink after anti-aliasing (distance ~150): count only solid pixels as run ink.
FAN_INK_DISTANCE = 200
# Columns either side of the dot column searched for an arc's ink: a 16 px Fluent arc meets that column
# at a half pixel, so its antialiased apex there is grey although the arc is fully lit.
ARC_INK_REACH = 2
# Lit parts differ by anti-aliasing only (a 1.5 px stroke peaks at 60..100 % coverage); unlit ones are far lighter.
SAME_COLOUR_DISTANCE = 120
# Tray icon cell in points; the battery field continues with the percentage text behind it.
ICON_CELL = 24
MIDLINE_TOLERANCE = 1.0
HEIGHT_TOLERANCE_PCT = 25
# Fluent stroke: 1.5 of 24; a solid run of the outer arc may add one anti-aliased row.
STROKE_PER_SIZE = 16
MIN_STROKE_TENTHS = 15
LOCK_STRIP_HEIGHT = 120
LOCK_STRIP_WIDTH = 460
LOCK_BRIGHT_LUMA = 200
LOCK_MIN_EXTRA_BRIGHT = 150
EXPECTED_PERCENT = 50
TRAY_LINE = re.compile(r"taskbar: icon field=net level=(\d) x=(\d+) y=(\d+) px=(\d+)")
FIELD_LINE = re.compile(r"taskbar: field (net|snd|battery) x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
GEOM_LINE = re.compile(r"taskbar: geom edge=\d+ x=(\d+) y=(\d+)")
LOCK_LINE = re.compile(r"lock: status bat=(\d) pct=(\d+) chg=(\d) net=(\d+) kind=(\d+) level=(\d)")


def read_serial(path):
    with open(path, "rb") as handle:
        return handle.read().decode("latin1")


def distance(a, b):
    return sum(abs(p - q) for p, q in zip(a, b))


def fan_runs(image, x, y, size):
    """Ink runs along the vertical line through the fan's dot, bottom to top: dot, then one run per arc."""
    pixels = image.load()
    column = x + size // 2
    crop = [pixels[i, j] for j in range(y, y + size) for i in range(x - 1, x + size + 1)]
    background = Counter(crop).most_common(1)[0][0]
    runs = []
    inside = False
    for j in range(y + size - 1, y - 1, -1):
        ink = distance(pixels[column, j], background) > FAN_INK_DISTANCE
        if ink and not inside:
            runs.append({"colour": pixels[column, j], "top": j, "bottom": j})
        elif ink:
            runs[-1]["top"] = j
        if ink:
            for i in range(column - ARC_INK_REACH, column + ARC_INK_REACH + 1):
                if distance(pixels[i, j], background) > distance(runs[-1]["colour"], background):
                    runs[-1]["colour"] = pixels[i, j]
        inside = ink
    return runs, ink_width(pixels, x, y, size, background)


def distinct_colours(colours):
    found = []
    for colour in colours:
        if all(distance(colour, other) > SAME_COLOUR_DISTANCE for other in found):
            found.append(colour)
    return found


def ink_width(pixels, x, y, size, background):
    """Widest ink extent of any row: a fan spreads sideways, a column of bars would not reach this."""
    widest = 0
    for j in range(y, y + size):
        xs = [i for i in range(x - 1, x + size + 1) if distance(pixels[i, j], background) > INK_DISTANCE]
        if xs:
            widest = max(widest, xs[-1] - xs[0] + 1)
    return widest


def check_tray(shot, serial_path):
    text = read_serial(serial_path)
    matches = TRAY_LINE.findall(text)
    if not matches:
        print("no WLAN level line on the serial port")
        return False
    level, x, y, size = (int(v) for v in matches[-1])
    geometry = GEOM_LINE.findall(text)
    if geometry:
        x += int(geometry[-1][0])
        y += int(geometry[-1][1])
    runs, width = fan_runs(Image.open(shot).convert("RGB"), x, y, size)
    # level 1 lights the dot only, every further level one more arc
    colours = distinct_colours([r["colour"] for r in runs])
    shaded = (0 < level < LEVEL_MAX) == (len(colours) > 1)
    spread = width >= size * MIN_FAN_WIDTH_PCT // 100
    print("tray level=%d runs=%d width=%d colours=%s shaded=%s" % (level, len(runs), width, [r["colour"] for r in runs], shaded))
    return len(runs) == FAN_PARTS and spread and shaded


def ink_box(image, x, y, w, h):
    """(top, bottom) rows of the ink inside a field's icon cell, or None."""
    pixels = image.load()
    crop = [pixels[i, j] for j in range(y, y + h) for i in range(x, x + w)]
    background = Counter(crop).most_common(1)[0][0]
    rows = [j for j in range(y, y + h)
            if any(distance(pixels[i, j], background) > INK_DISTANCE for i in range(x, x + w))]
    return (rows[0], rows[-1]) if rows else None


def tray_icon_boxes(image, text, scale):
    geometry = GEOM_LINE.findall(text)
    base_x, base_y = (int(geometry[-1][0]), int(geometry[-1][1])) if geometry else (0, 0)
    fields = {}
    for name, x, y, w, h in FIELD_LINE.findall(text):
        fields[name] = tuple(int(v) for v in (x, y, w, h))
    boxes = {}
    for name, (x, y, w, h) in fields.items():
        boxes[name] = ink_box(image, base_x + x, base_y + y, min(w, ICON_CELL * scale), h)
    return boxes


def check_inks(shot, serial_path, scale):
    """The fan shares its middle line, height and stroke with the speaker and the battery next to it."""
    text = read_serial(serial_path)
    image = Image.open(shot).convert("RGB")
    boxes = tray_icon_boxes(image, text, scale)
    missing = [n for n in ("net", "snd", "battery") if not boxes.get(n)]
    matches = TRAY_LINE.findall(text)
    if missing or not matches:
        print("tray inks missing: %s" % (missing or "no WLAN line"))
        return False
    mid = {n: (b[0] + b[1]) / 2 for n, b in boxes.items()}
    high = {n: b[1] - b[0] + 1 for n, b in boxes.items()}
    off = max(abs(mid["net"] - mid["snd"]), abs(mid["net"] - mid["battery"]))
    snd_high = high["snd"]
    similar = abs(high["net"] - snd_high) * 100 <= snd_high * HEIGHT_TOLERANCE_PCT
    _, x, y, size = (int(v) for v in matches[-1])
    geometry = GEOM_LINE.findall(text)
    if geometry:
        x += int(geometry[-1][0])
        y += int(geometry[-1][1])
    runs, _ = fan_runs(image, x, y, size)
    outer = runs[-1]["bottom"] - runs[-1]["top"] + 1 if runs else 0
    stroke_tenths = max(size * 10 // STROKE_PER_SIZE, MIN_STROKE_TENTHS)
    thin = 0 < outer <= (stroke_tenths + 9) // 10 + 1
    print("tray inks scale=%d mid=%s high=%s off=%.1f outer_run=%d" % (scale, mid, high, off, outer))
    return off <= MIDLINE_TOLERANCE and similar and thin


def bright_count(shot):
    image = Image.open(shot).convert("RGB")
    pixels = image.load()
    total = 0
    for y in range(image.height - LOCK_STRIP_HEIGHT, image.height - 8):
        for x in range(image.width - LOCK_STRIP_WIDTH, image.width - 8):
            r, g, b = pixels[x, y]
            if (r * 299 + g * 587 + b * 114) // 1000 > LOCK_BRIGHT_LUMA:
                total += 1
    return total


def check_lock(shot, serial_path, reference):
    matches = LOCK_LINE.findall(read_serial(serial_path))
    if not matches:
        print("no lock status line on the serial port")
        return False
    have, pct, charging, net, kind, level = (int(v) for v in matches[-1])
    extra = bright_count(shot) - bright_count(reference)
    print("lock bat=%d pct=%d net=%d kind=%d level=%d extra_bright=%d" % (have, pct, net, kind, level, extra))
    return have == 1 and pct == EXPECTED_PERCENT and extra >= LOCK_MIN_EXTRA_BRIGHT


def main():
    mode = sys.argv[1]
    if mode == "tray":
        sys.exit(0 if check_tray(sys.argv[2], sys.argv[3]) else 1)
    if mode == "inks":
        sys.exit(0 if check_inks(sys.argv[2], sys.argv[3], int(sys.argv[4])) else 1)
    sys.exit(0 if check_lock(sys.argv[2], sys.argv[3], sys.argv[4]) else 1)


main()
