#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare the start-button mark in a screenshot with an ideal vector render of the same artwork.

usage: measure.py <shot.ppm> <x> <y> <edge> [--block K]
       (x, y = top-left of the mark, edge = side in device px)
       --block K  counter-proof: the crop is first reduced K-fold and replicated back (the old
                  "small bitmap, pixel-replicated" look); the metrics must then turn red

The reference is assets/brand/mark.svg rasterised with 8x8 supersampling, composited on the
background colour found in the corner of the crop.  Output (one line):

  edge=N mae=F band_mae=F hard=F

  mae       mean absolute difference over all pixels and channels (levels 0..255)
  band_mae  the same, only where the reference has partial coverage (the antialiased edge band)
  hard      share of band pixels that carry NO antialiasing (within HARD_TOL of pure background or
            pure mark colour although the ideal edge covers them only partly) - a staircase
            (pixel replication) has many of them, a true render almost none
"""
import io
import subprocess
import sys
from pathlib import Path

from PIL import Image

SS = 8
HARD_TOL = 6
BAND_LO, BAND_HI = 0.12, 0.88
MARK_SVG = Path(__file__).resolve().parents[2] / "assets/brand/mark.svg"


def mix(bg, fg, cov):
    return tuple(bg[i] + (fg[i] - bg[i]) * cov / 255.0 for i in range(3))


def render_mark(edge):
    """The mark as RGBA at edge px: an SS-fold render, averaged with premultiplied alpha."""
    size = str(edge * SS)
    png = subprocess.run(["rsvg-convert", "-w", size, "-h", size, str(MARK_SVG)], check=True, capture_output=True).stdout
    big = Image.open(io.BytesIO(png)).convert("RGBA").convert("RGBa")
    return big.resize((edge, edge), Image.BOX).convert("RGBA")


def reference(edge, bg):
    """Ideal picture on bg, and for every antialiased edge pixel the pure mark colour under it."""
    mark = render_mark(edge).load()
    out = Image.new("RGB", (edge, edge))
    band = {}
    for y in range(edge):
        for x in range(edge):
            pixel = mark[x, y]
            out.putpixel((x, y), tuple(int(round(v)) for v in mix(bg, pixel[:3], pixel[3])))
            if BAND_LO < pixel[3] / 255.0 < BAND_HI:
                band[(x, y)] = pixel[:3]
    return out, band


def near(a, b):
    return all(abs(a[i] - b[i]) <= HARD_TOL for i in range(3))


def replicate(crop, edge, k):
    small = crop.resize((edge // k, edge // k), Image.BOX)
    big = small.resize((edge // k * k, edge // k * k), Image.NEAREST)
    out = crop.copy()
    out.paste(big, (0, 0))
    return out


def measure(path, x0, y0, edge, block=1):
    shot = Image.open(path).convert("RGB")
    crop = shot.crop((x0, y0, x0 + edge, y0 + edge))
    if block > 1:
        crop = replicate(crop, edge, block)
    bg = crop.getpixel((0, 0))
    ref, band = reference(edge, bg)
    total = 0
    band_total = 0
    hard = 0
    for y in range(edge):
        for x in range(edge):
            a = crop.getpixel((x, y))
            b = ref.getpixel((x, y))
            diff = sum(abs(a[i] - b[i]) for i in range(3)) / 3.0
            total += diff
            if (x, y) in band:
                band_total += diff
                if near(a, bg) or near(a, band[(x, y)]):
                    hard += 1
    n = max(len(band), 1)
    return "edge=%d mae=%.2f band_mae=%.2f hard=%.3f" % (edge, total / (edge * edge), band_total / n, hard / n)


if __name__ == "__main__":
    blk = int(sys.argv[6]) if len(sys.argv) > 6 and sys.argv[5] == "--block" else 1
    print(measure(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), blk))
