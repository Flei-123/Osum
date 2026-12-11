#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel helper of the Certus window-interaction gate (tools/certus/ui.sh).

    uishot.py bbox  <image> <rrggbb>            -> "x0 y0 x1 y1 count" of the exact colour, "none" when absent
    uishot.py geom  <screen> <canvas-dump>      -> click and strip-drag points in screen pixels (key=value lines)
    uishot.py mon   <cx> <cy> <dx> <dy> [--no-release]
                                                -> QEMU monitor script: click (cx,cy), then double click (dx,dy)

The page of the gate paints a blue box on a green background; both colours are found again in the screen shot and in
the canvas dump Certus writes, which gives the window origin without knowing where the window server put the window.
"""
import sys

from PIL import Image, ImageChops

BLUE = "0033aa"
GREEN = "00aa55"
HOME_STEPS = 12      # 12 x -120 pushes the pointer into the top left corner whatever it was before
MOVE_STEP = 120      # the PS/2 packet limit of QEMU's mouse_move
BAR_SCAN_ROWS = 36   # rows above the window top that are searched for a server-drawn title bar
BAR_DIFF = 90        # summed channel difference to the desktop that counts as "something is drawn here"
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


def cmd_geom(screen_path, dump_path):
    screen, dump = Image.open(screen_path), Image.open(dump_path)
    boxes = {name: (bbox(screen, col), bbox(dump, col)) for name, col in (("blue", BLUE), ("green", GREEN))}
    if any(s is None or d is None for s, d in boxes.values()):
        print("error=colours missing", file=sys.stderr)
        return 1
    (bs, bd), (gs, gd) = boxes["blue"], boxes["green"]
    origin_x, origin_y = gs[0] - gd[0], gs[1] - gd[1]
    print("screen_w=%d\nscreen_h=%d" % screen.size)
    print("canvas_w=%d\ncanvas_h=%d" % dump.size)
    print("origin_x=%d\norigin_y=%d" % (origin_x, origin_y))
    print("click_x=%d\nclick_y=%d" % ((bs[0] + bs[2]) // 2, (bs[1] + bs[3]) // 2))
    print("drag_x=%d\ndrag_y=%d" % (origin_x + int(dump.size[0] * DRAG_FRACTION), origin_y + STRIP_MARGIN))
    print("blue_w=%d\ngreen_x1=%d\ngreen_y1=%d" % (bs[2] - bs[0], gs[2], gs[3]))
    print("bar_rows=%d" % server_bar_rows(screen, origin_x + dump.size[0] // 2, origin_y))
    return 0


def server_bar_rows(screen, x, window_top):
    """Rows just above the window whose colour is not the desktop's: a title bar the server drew above the strip."""
    desktop = screen.convert("RGB").getpixel((screen.size[0] - 3, screen.size[1] - 3))
    first, last = max(0, window_top - BAR_SCAN_ROWS), max(0, window_top - 4)
    rows = 0
    for y in range(first, last):
        pix = screen.convert("RGB").getpixel((x, y))
        rows += sum(abs(a - b) for a, b in zip(pix, desktop)) > BAR_DIFF
    return rows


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
    if len(argv) >= 4 and argv[1] == "geom":
        return cmd_geom(argv[2], argv[3])
    if len(argv) >= 6 and argv[1] == "mon":
        return cmd_mon(argv[2:])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
