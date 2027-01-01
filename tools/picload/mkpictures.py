#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""mkpictures.py <dir>: the test pictures of tools/picload, photo sized. Four colour quadrants (with noise, so the
files are as heavy as real photos) make orientation and scaling errors visible."""
import os
import struct
import sys
import zlib

from PIL import Image, ImageDraw

QUADRANTS = [(200, 40, 40), (40, 180, 60), (40, 70, 200), (220, 200, 50)]


def photo(w, h):
    im = Image.new("RGB", (w, h))
    draw = ImageDraw.Draw(im)
    for i, colour in enumerate(QUADRANTS):
        x, y = (i % 2) * w // 2, (i // 2) * h // 2
        draw.rectangle((x, y, x + w // 2, y + h // 2), fill=colour)
    noise = Image.effect_noise((w // 2, h // 2), 24).resize((w, h)).convert("RGB")
    return Image.blend(im, noise, 0.15)


def exif_orientation(value):
    exif = Image.Exif()
    exif[274] = value
    return exif.tobytes()


def huge_png_header(w, h):
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    chunk = struct.pack(">I", len(ihdr)) + b"IHDR" + ihdr + struct.pack(">I", zlib.crc32(b"IHDR" + ihdr))
    return b"\x89PNG\r\n\x1a\n" + chunk


def main(out):
    def path(name):
        return os.path.join(out, name)

    os.makedirs(out, exist_ok=True)
    photo(4000, 3000).save(path("p12.jpg"), quality=92)
    photo(4000, 3000).save(path("p12-turned.jpg"), quality=92, exif=exif_orientation(6))
    large = photo(8160, 6120)
    large.save(path("p50.jpg"), quality=92)
    large.save(path("p50-progressive.jpg"), quality=85, progressive=True)
    photo(6000, 4000).save(path("big.png"), compress_level=1)
    photo(640, 480).save(path("small.png"))
    open(path("broken.jpg"), "wb").write(b"\xff\xd8\xff\xe0\x00\x10JFIF" + b"not a picture" * 40)
    good = open(path("small.png"), "rb").read()
    open(path("broken.png"), "wb").write(good[:len(good) // 2])
    open(path("text.jpg"), "wb").write(b"just some words, no picture at all\n" * 4)
    open(path("too-many-pixels.png"), "wb").write(huge_png_header(10000, 8000))
    with open(path("too-many-bytes.jpg"), "wb") as f:
        f.write(open(path("p12.jpg"), "rb").read())
        f.truncate(34 * 1024 * 1024)


if __name__ == "__main__":
    main(sys.argv[1])
