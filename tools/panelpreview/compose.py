#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Lay the panel pictures of osumrun (PAM, BGRA) on a blurred wallpaper with round corners, as the window server does.

    compose.py <run-dir> <out-dir> <light|dark> <page>...

Exit status 1 when a page has no picture.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

MARGIN = 24
BLUR = 40
RADIUS_POINTS = 18
PANEL_POINTS = 448
WALLPAPER = {"dark": ((18, 44, 96), (120, 60, 140)), "light": ((150, 190, 240), (245, 205, 190))}


def read_pam(path):
    raw = open(path, "rb").read()
    head, pixels = raw.split(b"ENDHDR\n", 1)
    fields = dict(line.split(b" ", 1) for line in head.split(b"\n") if b" " in line)
    size = int(fields[b"WIDTH"]), int(fields[b"HEIGHT"])
    return Image.frombytes("RGBA", size, pixels, "raw", "BGRA")


def wallpaper(size, mode):
    """Two colours and a few bright spots: enough to judge the glass."""
    first, second = WALLPAPER[mode]
    picture = Image.linear_gradient("L").resize(size)
    picture = Image.composite(Image.new("RGB", size, second), Image.new("RGB", size, first), picture)
    draw = ImageDraw.Draw(picture)
    for i in range(6):
        x, y = size[0] * (i * 37 % 100) // 100, size[1] * (i * 61 % 100) // 100
        draw.ellipse((x - 60, y - 60, x + 60, y + 60), fill=(230, 240, 255))
    return picture


def compose(panel, mode):
    size = panel.width + 2 * MARGIN, panel.height + 2 * MARGIN
    picture = wallpaper(size, mode)
    box = (MARGIN, MARGIN, MARGIN + panel.width, MARGIN + panel.height)
    pane = picture.filter(ImageFilter.GaussianBlur(BLUR)).crop(box).convert("RGBA")
    pane.alpha_composite(panel)
    corners = Image.new("L", panel.size, 0)
    radius = RADIUS_POINTS * panel.width // PANEL_POINTS
    ImageDraw.Draw(corners).rounded_rectangle((0, 0, panel.width - 1, panel.height - 1), radius, fill=255)
    picture.paste(pane.convert("RGB"), box[:2], corners)
    return picture


def main():
    if len(sys.argv) < 5:
        raise SystemExit(__doc__)
    run_dir, out_dir, mode, pages = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
    missing = 0
    for page in pages:
        path = os.path.join(run_dir, "panel-%s.pam" % page)
        if not os.path.exists(path):
            print("panelpreview: page %s FAILED, see panel-%s.log" % (page, page))
            missing += 1
            continue
        compose(read_pam(path), mode).save(os.path.join(out_dir, "panel-%s.png" % page))
    sys.exit(1 if missing else 0)


main()
