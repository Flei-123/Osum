#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compares the kernel's screen with the replayed frame and writes screen.png, replay.png and diff.png.

usage: replay_diff.py <folder with screen.raw and replay.raw> <width> <height>
Prints `compared=<n> differ=<n> box=<x0,y0,x1,y1>`.
"""
import sys

from PIL import Image, ImageChops

# float blending of the shader against the kernel's integer maths
TOLERANCE = 1


def load(path, size):
    with open(path, "rb") as f:
        return Image.frombytes("RGB", size, f.read(), "raw", "BGRX")


def main():
    folder, size = sys.argv[1], (int(sys.argv[2]), int(sys.argv[3]))
    screen = load(folder + "/screen.raw", size)
    replay = load(folder + "/replay.raw", size)
    red, green, blue = ImageChops.difference(screen, replay).split()
    worst = ImageChops.lighter(ImageChops.lighter(red, green), blue)
    mask = worst.point(lambda v: 255 if v > TOLERANCE else 0)
    marked = screen.point(lambda v: v // 3)
    marked.paste((255, 0, 255), (0, 0), mask)
    screen.save(folder + "/screen.png")
    replay.save(folder + "/replay.png")
    marked.save(folder + "/diff.png")
    box = mask.getbbox()
    print("compared=%d differ=%d box=%s" % (size[0] * size[1], mask.histogram()[255],
                                            ",".join(map(str, box)) if box else "none"))


if __name__ == "__main__":
    main()
