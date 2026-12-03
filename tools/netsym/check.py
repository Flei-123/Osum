#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys
from collections import Counter

from PIL import Image

BAR_COUNT = 4
INK_DISTANCE = 90
LOCK_STRIP_HEIGHT = 120
LOCK_STRIP_WIDTH = 460
LOCK_BRIGHT_LUMA = 200
LOCK_MIN_EXTRA_BRIGHT = 150
EXPECTED_PERCENT = 50
TRAY_LINE = re.compile(r"taskbar: icon field=net bars=(\d) x=(\d+) y=(\d+) px=(\d+)")
GEOM_LINE = re.compile(r"taskbar: geom edge=\d+ x=(\d+) y=(\d+)")
LOCK_LINE = re.compile(r"lock: status bat=(\d) pct=(\d+) chg=(\d) net=(\d+) kind=(\d+) level=(\d)")


def read_serial(path):
    with open(path, "rb") as handle:
        return handle.read().decode("latin1")


def distance(a, b):
    return sum(abs(p - q) for p, q in zip(a, b))


def bar_runs(image, x, y, size):
    pixels = image.load()
    crop = [pixels[i, j] for j in range(y, y + size) for i in range(x - 1, x + size + 1)]
    background = Counter(crop).most_common(1)[0][0]
    runs = []
    current = None
    for column in range(x - 1, x + size + 1):
        ink = [pixels[column, j] for j in range(y, y + size) if distance(pixels[column, j], background) > INK_DISTANCE]
        if ink and current is None:
            current = {"height": len(ink), "columns": [ink]}
        elif ink:
            current["height"] = max(current["height"], len(ink))
            current["columns"].append(ink)
        elif current is not None:
            runs.append(close_run(current, background))
            current = None
    if current is not None:
        runs.append(close_run(current, background))
    return runs


def close_run(run, background):
    middle = run["columns"][len(run["columns"]) // 2]
    return {"height": run["height"], "colour": max(middle, key=lambda pixel: distance(pixel, background))}


def check_tray(shot, serial_path):
    text = read_serial(serial_path)
    matches = TRAY_LINE.findall(text)
    if not matches:
        print("no WLAN bars line on the serial port")
        return False
    bars, x, y, size = (int(v) for v in matches[-1])
    geometry = GEOM_LINE.findall(text)
    if geometry:
        x += int(geometry[-1][0])
        y += int(geometry[-1][1])
    runs = bar_runs(Image.open(shot).convert("RGB"), x, y, size)
    heights = [r["height"] for r in runs]
    rising = len(runs) == BAR_COUNT and all(a < b for a, b in zip(heights, heights[1:]))
    colours = {r["colour"] for r in runs}
    shaded = (0 < bars < BAR_COUNT) == (len(colours) > 1)
    print("tray bars=%d runs=%d heights=%s colours=%s shaded=%s" % (bars, len(runs), heights, [r["colour"] for r in runs], shaded))
    return rising and shaded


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
    sys.exit(0 if check_lock(sys.argv[2], sys.argv[3], sys.argv[4]) else 1)


main()
