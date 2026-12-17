#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Evidence montage: the four corners of a rectangle, magnified.

usage: crops.py <ppm> <x> <y> <w> <h> <size> <zoom> <out.png>
Each tile is `size` x `size` pixels around one corner (nearest-neighbour magnified), order: top-left, top-right,
bottom-left, bottom-right.
"""
import sys

from PIL import Image


def main():
    path, x, y, w, h, size, zoom, out = sys.argv[1:9]
    x, y, w, h, size, zoom = (int(v) for v in (x, y, w, h, size, zoom))
    im = Image.open(path).convert("RGB")
    half = size // 2
    centres = ((x, y), (x + w, y), (x, y + h), (x + w, y + h))
    sheet = Image.new("RGB", (2 * size * zoom + 4, 2 * size * zoom + 4), (255, 0, 255))
    for n, (cx, cy) in enumerate(centres):
        tile = im.crop((cx - half, cy - half, cx + half, cy + half)).resize((size * zoom, size * zoom), Image.NEAREST)
        sheet.paste(tile, ((n % 2) * (size * zoom + 4), (n // 2) * (size * zoom + 4)))
    sheet.save(out)


main()
