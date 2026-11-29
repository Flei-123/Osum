#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys
from pathlib import Path

from PIL import Image

BUTTON = (372, 200, 467, 228)
BAND_OUT = 5
MIN_RING_PIXELS = 120
MAX_IDLE_PIXELS = 5
RING_MIN_WIDTH = 2
RING_MAX_WIDTH = 4


def is_ring_blue(p):
    return p[2] > 150 and p[0] < 110 and p[1] < 150 and p[2] - p[0] > 80


def band_pixels(img):
    x0, y0, x1, y1 = BUTTON
    count = 0
    for y in range(y0 - BAND_OUT, y1 + BAND_OUT):
        for x in range(x0 - BAND_OUT, x1 + BAND_OUT):
            inside = x0 <= x < x1 and y0 <= y < y1
            if not inside and is_ring_blue(img.getpixel((x, y))):
                count += 1
    return count


def ring_width(img):
    x0, y0, x1, y1 = BUTTON
    xm = (x0 + x1) // 2
    width = 0
    for y in range(y0 - BAND_OUT - 2, y0 + 3):
        if is_ring_blue(img.getpixel((xm, y))):
            width += 1
    return width


def main():
    root = Path(sys.argv[1])
    shots = {}
    for name in ("idle", "click", "tab"):
        f = root / ("%s.ppm" % name)
        if not f.exists():
            print("FAIL missing screenshot %s" % name)
            return 1
        shots[name] = Image.open(f).convert("RGB")
    failed = 0
    idle, click, tab = (band_pixels(shots[n]) for n in ("idle", "click", "tab"))
    print("ring pixels around the button: idle=%d click=%d tab=%d" % (idle, click, tab))
    if idle > MAX_IDLE_PIXELS:
        print("FAIL ring visible at idle")
        failed += 1
    if click > MAX_IDLE_PIXELS:
        print("FAIL ring visible after a mouse click")
        failed += 1
    if tab < MIN_RING_PIXELS:
        print("FAIL no ring after Tab")
        failed += 1
    width = ring_width(shots["tab"])
    print("ring width at the top edge: %d px" % width)
    if tab >= MIN_RING_PIXELS and not RING_MIN_WIDTH <= width <= RING_MAX_WIDTH:
        print("FAIL ring is %d px wide, expected %d to %d" % (width, RING_MIN_WIDTH, RING_MAX_WIDTH))
        failed += 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
