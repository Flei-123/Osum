#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys
from pathlib import Path

from PIL import Image

BUTTON = (373, 199, 467, 229)
CLICKED_BUTTON = (279, 199, 371, 229)
BAND_OUT = 5
EDGE_MARGIN = 8
MIN_RING_PIXELS = 120
MAX_IDLE_PIXELS = 5
RING_MIN_WIDTH = 2
RING_MAX_WIDTH = 4


def is_ring_blue(p):
    return p[2] > 150 and p[0] < 110 and p[1] < 150 and p[2] - p[0] > 80


def band_pixels(img, box=BUTTON):
    x0, y0, x1, y1 = box
    count = 0
    for x in range(x0 + EDGE_MARGIN, x1 - EDGE_MARGIN):
        for y in list(range(y0 - BAND_OUT, y0)) + list(range(y1, y1 + BAND_OUT)):
            if is_ring_blue(img.getpixel((x, y))):
                count += 1
    return count


def ring_width(img):
    x0, y0, x1, y1 = BUTTON
    xm = (x0 + x1) // 2
    return sum(1 for y in range(y0 - BAND_OUT, y0) if is_ring_blue(img.getpixel((xm, y))))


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
    idle = band_pixels(shots["idle"]) + band_pixels(shots["idle"], CLICKED_BUTTON)
    click = band_pixels(shots["click"]) + band_pixels(shots["click"], CLICKED_BUTTON)
    tab = band_pixels(shots["tab"])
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
