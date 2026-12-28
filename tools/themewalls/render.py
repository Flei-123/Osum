#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Renders the built-in colour themes of the background from the default picture: `python3 tools/themewalls/render.py`.

Each theme is the chain of CSS filters the accepted design applies to the lake (filter matrices of the CSS
Filter Effects specification, clamped after every step like a browser does)."""
import math
from pathlib import Path

import numpy as np
from PIL import Image

WALLPAPERS = Path(__file__).resolve().parents[2] / "assets" / "wallpapers"
SOURCE = WALLPAPERS / "lake.jpg"
SIZE = (2560, 1440)
QUALITY = 85


def saturate(amount):
    return np.array([
        [0.213 + 0.787 * amount, 0.715 - 0.715 * amount, 0.072 - 0.072 * amount],
        [0.213 - 0.213 * amount, 0.715 + 0.285 * amount, 0.072 - 0.072 * amount],
        [0.213 - 0.213 * amount, 0.715 - 0.715 * amount, 0.072 + 0.928 * amount]])


def hue_rotate(degrees):
    cos, sin = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    base = np.array([[0.213, 0.715, 0.072]] * 3)
    with_cos = np.array([[0.787, -0.715, -0.072], [-0.213, 0.285, -0.072], [-0.213, -0.715, 0.928]])
    with_sin = np.array([[-0.213, -0.715, 0.928], [0.143, 0.140, -0.283], [-0.787, 0.715, 0.072]])
    return base + cos * with_cos + sin * with_sin


def sepia(amount):
    full = np.array([[0.393, 0.769, 0.189], [0.349, 0.686, 0.168], [0.272, 0.534, 0.131]])
    return np.eye(3) * (1 - amount) + full * amount


def brightness(amount):
    return np.eye(3) * amount


THEMES = {
    "polar": [hue_rotate(70)],
    "dusk": [sepia(0.5), saturate(2), hue_rotate(-18)],
    "violet": [hue_rotate(35), saturate(1.3)],
    "slate": [saturate(0.15)],
    "deep": [hue_rotate(-25), brightness(0.7)],
}


def apply(pixels, chain):
    for matrix in chain:
        pixels = np.clip(pixels @ matrix.T.astype(np.float32), 0, 255)
    return pixels


def main():
    source = Image.open(SOURCE).convert("RGB").resize(SIZE, Image.LANCZOS)
    pixels = np.asarray(source, np.float32)
    for name, chain in THEMES.items():
        picture = Image.fromarray(np.round(apply(pixels, chain)).astype("uint8"))
        picture.save(WALLPAPERS / f"{name}.jpg", quality=QUALITY, optimize=True)


if __name__ == "__main__":
    main()
