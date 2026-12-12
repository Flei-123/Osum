#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel helper of the Certus window-interaction gate (tools/certus/ui.sh).

    uishot.py bbox  <image> <rrggbb>            -> "x0 y0 x1 y1 count" of the exact colour, "none" when absent
    uishot.py geom  <screen>                    -> click and strip-drag points in screen pixels (key=value lines)
    uishot.py strip <screen> <chrome_h> <right> <down>
                                                -> "rrggbb" of the tab strip: <right> pixels left of the page's right
                                                   edge, <down> pixels below the window top (page top - chrome_h)
    uishot.py mon   <cx> <cy> <dx> <dy> [--no-release]
                                                -> QEMU monitor script: click (cx,cy), then double click (dx,dy)

The page of the gate paints a blue box on a green background; both colours are found in the screen shot, and the
window top follows from the desktop colour above the page, so it does not matter where the window server put the window.
"""
import sys

from PIL import Image, ImageChops

BLUE = "0033aa"
GREEN = "00aa55"
HOME_STEPS = 12      # 12 x -120 pushes the pointer into the top left corner whatever it was before
MOVE_STEP = 120      # the PS/2 packet limit of QEMU's mouse_move
DESKTOP_DIFF = 6     # summed channel difference below which a pixel is the bare desktop
STRIP_MARGIN = 8     # rows below the window top: inside the title strip at every scale
DRAG_FRACTION = 0.65  # of the canvas width: right of the tabs, left of the caption buttons at 100 % .. 200 %


def colour_mask(im, hexcol):
    want = [int(hexcol[i:i + 2], 16) for i in (0, 2, 4)]
    planes = [chan.point(lambda v, w=w: 255 if v == w else 0) for chan, w in zip(im.convert("RGB").split(), want)]
    return ImageChops.multiply(ImageChops.multiply(planes[0], planes[1]), planes[2])


def bbox(im, hexcol):
    mask = colour_mask(im, hexcol)
    box = mask.getbbox()
    if box is None:
        return None
    return box[0], box[1], box[2], box[3], mask.histogram()[255]


def cmd_bbox(path, hexcol):
    box = bbox(Image.open(path), hexcol)
    print("none" if box is None else "%d %d %d %d %d" % box)
    return 0 if box else 1


def window_top(screen, x, green_top):
    """First row of the window above the page: rows up to the desktop colour belong to the window (the gate boots
    without shadows or blur, so the edge is crisp)."""
    rgb = screen.convert("RGB")
    desktop = rgb.getpixel((rgb.size[0] - 3, rgb.size[1] - 3))
    y = green_top
    while y > 0 and sum(abs(a - b) for a, b in zip(rgb.getpixel((x, y - 1)), desktop)) > DESKTOP_DIFF:
        y -= 1
    return y


def cmd_geom(screen_path):
    screen = Image.open(screen_path)
    blue, green = bbox(screen, BLUE), bbox(screen, GREEN)
    if blue is None or green is None:
        print("error=page colours not on the screen", file=sys.stderr)
        return 1
    width = green[2] - green[0]
    top = window_top(screen, green[0] + width // 2, green[1])
    print("screen_w=%d\nscreen_h=%d" % screen.size)
    print("click_x=%d\nclick_y=%d" % ((blue[0] + blue[2]) // 2, (blue[1] + blue[3]) // 2))
    print("drag_x=%d\ndrag_y=%d" % (green[0] + int(width * DRAG_FRACTION), top + STRIP_MARGIN))
    print("blue_w=%d\ngreen_x1=%d\ngreen_y1=%d" % (blue[2] - blue[0], green[2], green[3]))
    print("chrome_h=%d" % (green[1] - top))
    return 0


def cmd_strip(path, chrome_h, right, down):
    screen = Image.open(path).convert("RGB")
    green = bbox(screen, GREEN)
    if green is None:
        print("error=page colours not on the screen", file=sys.stderr)
        return 1
    top = green[1] - chrome_h
    print("%02x%02x%02x" % screen.getpixel((green[2] - right, top + down)))
    return 0


def moves(dx, dy):
    while dx or dy:
        sx, sy = max(-MOVE_STEP, min(MOVE_STEP, dx)), max(-MOVE_STEP, min(MOVE_STEP, dy))
        yield "mouse_move %d %d" % (sx, sy)
        dx, dy = dx - sx, dy - sy


def cmd_mon(args):
    release = "--no-release" not in args
    cx, cy, dx, dy = (int(a) for a in args[:4])
    out = ["mouse_move -120 -120"] * HOME_STEPS
    out += ["warte 0.5"]
    out += list(moves(cx, cy))
    out += ["warte 0.4", "mouse_button 1"]
    out += ["warte 0.15"] + (["mouse_button 0"] if release else [])
    out += ["warte 1.5"]
    out += list(moves(dx - cx, dy - cy))
    out += ["warte 0.4"]
    for _ in range(2):
        out += ["mouse_button 1", "warte 0.05", "mouse_button 0", "warte 0.05"]
    out += ["warte 3.0"]
    print("\n".join(out))
    return 0


def main(argv):
    if len(argv) >= 4 and argv[1] == "bbox":
        return cmd_bbox(argv[2], argv[3])
    if len(argv) >= 3 and argv[1] == "geom":
        return cmd_geom(argv[2])
    if len(argv) >= 6 and argv[1] == "strip":
        return cmd_strip(argv[2], *(int(a) for a in argv[3:6]))
    if len(argv) >= 6 and argv[1] == "mon":
        return cmd_mon(argv[2:])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
