#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Name what a screendump of the bindrescue gate shows: dead, picture or blank.

dead: the magenta surface the test driver moved the scanout to; picture: something drawn by the kernel.
"""
import sys

MAGENTA = b"\xff\x00\xff"
BLACK = b"\x00\x00\x00"
DEAD_SHARE = 0.5
LIT_SHARE = 0.005


def pixels(path):
    with open(path, "rb") as file:
        _magic, size, _maxval, data = file.read().split(b"\n", 3)
    width, height = (int(word) for word in size.split())
    return [data[at:at + 3] for at in range(0, width * height * 3, 3)]


def classify(path):
    shown = pixels(path)
    if shown.count(MAGENTA) > DEAD_SHARE * len(shown):
        return "dead"
    lit = len(shown) - shown.count(BLACK)
    if lit > LIT_SHARE * len(shown) and len(set(shown)) > 1:
        return "picture"
    return "blank"


if __name__ == "__main__":
    print(classify(sys.argv[1]))
