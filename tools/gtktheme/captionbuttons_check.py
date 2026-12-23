#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""captionbuttons_check.py <outdir> [hover]: Firefox shows Win11 caption buttons (square, flat, native width, full strip height), not grey circles.

<outdir>/idle.ppm: each of the three buttons has a glyph and a flat background around it (a circle would leave a
tone step inside the button rectangle). With `hover`, <outdir>/hover_close.ppm must show the close button fully red
(#c42b1c, corners included = square) and hover_max.ppm a square hover tone. Prints red/green lines; exit 1 on red.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "linuxapps"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import csdcheck  # noqa: E402
import nativetokens  # noqa: E402
from PIL import Image  # noqa: E402

# Native frame size (tokens), screen px at CSD_SCALE_PCT.
_NATIVE = nativetokens.native_metrics()
_SCALE_PCT = int(os.environ.get("CSD_SCALE_PCT", "100"))
BUTTON_W = _NATIVE["caption_width"] * _SCALE_PCT // 100
BUTTON_H = nativetokens.FIREFOX_STRIP_H * _SCALE_PCT // 100
BUTTON_NAMES = ("close", "maximize", "minimize")
GLYPH_RADIUS = 7          # the 10 px glyph plus anti-aliasing
RING_INSET = 5            # keeps clear of the window corner and the neighbouring button
FLAT_TOLERANCE = 8        # a Firefox round button differs from the bar by ~18-25 levels
GLYPH_TOLERANCE = 40
MIN_GLYPH_PIXELS = 8
CLOSE_RED = (0xC4, 0x2B, 0x1C)
RED_TOLERANCE = 14
HOVER_MIN_STEP = 12       # hover tone must differ from the bar by at least this much


def distance(a, b):
    return max(abs(a[i] - b[i]) for i in range(3))


def button_box(window, index):
    """Top-left corner of button `index` (0 = close) counted from the window's right edge."""
    return window[2] + 1 - BUTTON_W * (index + 1), window[1]


def ring_pixels(img, x0, y0):
    """Pixels of the button's left half outside the glyph box and the rim (the pointer rests right of the centre)."""
    cx, cy = x0 + BUTTON_W // 2, y0 + BUTTON_H // 2
    px = img.load()
    return [px[x, y] for x in range(x0 + RING_INSET, cx)
            for y in range(y0 + RING_INSET, y0 + BUTTON_H - RING_INSET)
            if abs(x - cx) > GLYPH_RADIUS or abs(y - cy) > GLYPH_RADIUS]


def median_pixel(pixels):
    return tuple(sorted(p[i] for p in pixels)[len(pixels) // 2] for i in range(3))


def check_idle(img, window):
    problems = []
    for index, name in enumerate(BUTTON_NAMES):
        x0, y0 = button_box(window, index)
        ring = ring_pixels(img, x0, y0)
        bar = median_pixel(ring)
        steps = max(distance(p, bar) for p in ring)
        if steps > FLAT_TOLERANCE:
            problems.append("%s button is not flat (tone step %d, a round button leaves ~20)" % (name, steps))
        cx, cy = x0 + BUTTON_W // 2, y0 + BUTTON_H // 2
        glyph = sum(1 for x in range(cx - GLYPH_RADIUS, cx + GLYPH_RADIUS + 1) for y in range(cy - GLYPH_RADIUS, cy + GLYPH_RADIUS + 1)
                    if distance(img.getpixel((x, y)), bar) > GLYPH_TOLERANCE)
        if glyph < MIN_GLYPH_PIXELS:
            problems.append("%s button shows no glyph (%d pixels)" % (name, glyph))
    return problems


def corner_samples(x0, y0):
    """Points near two left corners, the top middle and the left middle of a button (the pointer covers the right/bottom area)."""
    return [(x0 + 3, y0 + 3), (x0 + 3, y0 + BUTTON_H - 4), (x0 + BUTTON_W // 2, y0 + 2), (x0 + 3, y0 + BUTTON_H // 2)]


def check_hover(out, window, idle):
    problems = []
    bar = median_pixel(ring_pixels(idle, *button_box(window, 1)))
    for shot, index, red in (("hover_close", 0, True), ("hover_max", 1, False)):
        img = Image.open(os.path.join(out, shot + ".ppm")).convert("RGB")
        x0, y0 = button_box(window, index)
        tones = [img.getpixel(p) for p in corner_samples(x0, y0)]
        if red and any(distance(t, CLOSE_RED) > RED_TOLERANCE for t in tones):
            problems.append("close hover is not square #c42b1c: %s" % tones)
        if not red and (distance(median_pixel(tones), bar) < HOVER_MIN_STEP or any(distance(t, tones[0]) > FLAT_TOLERANCE for t in tones)):
            problems.append("maximize hover is not a square tone step: %s" % tones)
    return problems


def main():
    out = sys.argv[1]
    idle = Image.open(os.path.join(out, "idle.ppm")).convert("RGB")
    window = csdcheck.bbox(idle)
    if window is None:
        print("red no window in %s/idle.ppm" % out)
        return 1
    problems = check_idle(idle, window)
    if "hover" in sys.argv[2:]:
        problems += check_hover(out, window, idle)
    for problem in problems:
        print("red " + problem)
    if not problems:
        print("green square flat caption buttons with glyphs%s" % (", hover tones ok" if "hover" in sys.argv[2:] else ""))
    return 1 if problems else 0


sys.exit(main())
