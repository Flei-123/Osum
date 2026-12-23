#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judge a screendump of the window probe: all four quadrant colours must be on screen.  judge.py SHOT.ppm"""
import sys

COLOURS = {"red": b"\xff\x00\x00", "green": b"\x00\xff\x00", "blue": b"\x00\x00\xff", "white": b"\xff\xff\xff"}
MIN_PIXELS = 30000  # a quadrant of the 640x360 window holds 57600


def read_ppm(path):
    with open(path, "rb") as handle:
        data = handle.read()
    magic, width, height, _depth, pixels = data.split(maxsplit=4)
    if magic != b"P6":
        raise SystemExit("not a binary PPM: " + path)
    return int(width), int(height), pixels


def main():
    width, height, pixels = read_ppm(sys.argv[1])
    counts = dict.fromkeys(COLOURS, 0)
    names = {value: name for name, value in COLOURS.items()}
    for at in range(0, width * height * 3, 3):
        name = names.get(pixels[at:at + 3])
        if name:
            counts[name] += 1
    print(" ".join("%s=%d" % item for item in counts.items()))
    sys.exit(0 if all(count >= MIN_PIXELS for count in counts.values()) else 1)


if __name__ == "__main__":
    main()
