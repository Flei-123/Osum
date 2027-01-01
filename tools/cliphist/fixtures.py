#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Picture entries for the gate: a landscape, a portrait and a damaged PNG. usage: fixtures.py <dir>
import struct
import sys
import zlib

RED = (220, 40, 40)
GREEN = (30, 170, 60)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png(w, h, idat):
    head = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def solid(w, h, rgb):
    row = b"\x00" + bytes(rgb) * w
    return png(w, h, zlib.compress(row * h))


def main():
    out = sys.argv[1]
    files = {"red": solid(1600, 1000, RED), "green": solid(300, 900, GREEN), "bad": png(100, 100, b"x\x9c" + b"\xff" * 300)}
    for name, data in files.items():
        with open(f"{out}/{name}.png", "wb") as f:
            f.write(data)


if __name__ == "__main__":
    main()
