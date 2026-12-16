#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare the start-button mark in a screenshot with an ideal vector render of the same artwork.

usage: measure.py <shot.ppm> <x> <y> <edge> [--block K]
       (x, y = top-left of the mark, edge = side in device px)
       --block K  counter-proof: the crop is first reduced K-fold and replicated back (the old
                  "small bitmap, pixel-replicated" look); the metrics must then turn red

The reference is the artwork of lib tbstartlogo.fi (viewBox 64) rasterised with 8x8 supersampling,
composited on the background colour found in the corner of the crop; the ring colour is read from
the screenshot at mid-ring.  Output (one line):

  edge=N mae=F band_mae=F hard=F

  mae       mean absolute difference over all pixels and channels (levels 0..255)
  band_mae  the same, only where the reference has partial coverage (the antialiased edge band)
  hard      share of band pixels that carry NO antialiasing (within HARD_TOL of pure background or
            pure ring colour although the ideal edge covers them only partly) - a staircase
            (pixel replication) has many of them, a true render almost none
"""
import sys
from PIL import Image, ImageDraw

SS = 8
HARD_TOL = 6
BAND_LO, BAND_HI = 0.12, 0.88
RING_R, RING_W = 22.35, 10.3
LIGHT = (0x05, 0xEE, 0xFA)
DARK = (0x0A, 0x80, 0x98)
LIGHT_TRI = [(41, 22.5), (27.5, 28), (36.5, 35)]
DARK_TRI = [(23, 41), (27.5, 28), (36.5, 35)]


def coverage_layer(edge, draw_fn):
    big = Image.new("L", (edge * SS, edge * SS), 0)
    draw_fn(ImageDraw.Draw(big), edge * SS / 64.0)
    return big.resize((edge, edge), Image.BOX)


def ring(d, k):
    o = (RING_R + RING_W / 2) * k
    i = (RING_R - RING_W / 2) * k
    c = 32 * k
    d.ellipse([c - o, c - o, c + o, c + o], fill=255)
    d.ellipse([c - i, c - i, c + i, c + i], fill=0)


def tri(points):
    def f(d, k):
        d.polygon([(px * k, py * k) for px, py in points], fill=255)
    return f


def mix(bg, fg, cov):
    return tuple(bg[i] + (fg[i] - bg[i]) * cov / 255.0 for i in range(3))


def reference(edge, bg, ring_rgb):
    cov_ring = coverage_layer(edge, ring)
    cov_light = coverage_layer(edge, tri(LIGHT_TRI))
    cov_dark = coverage_layer(edge, tri(DARK_TRI))
    out = Image.new("RGB", (edge, edge))
    band = {}
    for y in range(edge):
        for x in range(edge):
            px = mix(bg, ring_rgb, cov_ring.getpixel((x, y)))
            px = mix(px, LIGHT, cov_light.getpixel((x, y)))
            px = mix(px, DARK, cov_dark.getpixel((x, y)))
            out.putpixel((x, y), tuple(int(round(v)) for v in px))
            c = max(cov_ring.getpixel((x, y)), cov_light.getpixel((x, y)), cov_dark.getpixel((x, y))) / 255.0
            if BAND_LO < c < BAND_HI:
                band[(x, y)] = True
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
    ring_rgb = crop.getpixel((int(round(edge * (32 - RING_R) / 64.0)), edge // 2))
    ref, band = reference(edge, bg, ring_rgb)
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
                if near(a, bg) or near(a, ring_rgb):
                    hard += 1
    n = max(len(band), 1)
    return "edge=%d mae=%.2f band_mae=%.2f hard=%.3f" % (edge, total / (edge * edge), band_total / n, hard / n)


if __name__ == "__main__":
    blk = int(sys.argv[6]) if len(sys.argv) > 6 and sys.argv[5] == "--block" else 1
    print(measure(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), blk))
