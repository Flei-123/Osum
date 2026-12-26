# SPDX-License-Identifier: GPL-2.0-only
"""desktop.py <before.ppm> <after.ppm> <WxH>: both pictures show a live desktop of that size, not the shim's test card.
The pointer moved between them, so a frozen or detached desktop shows the same picture twice."""
import sys

CARD_BORDER = (255, 255, 0)
# Background, pointer and its smooth edge; the image has no programs that would draw more.
MIN_COLORS = 8


def read_ppm(path):
    with open(path, "rb") as f:
        magic, size, depth, pixels = f.read().split(b"\n", 3)
    if magic != b"P6" or depth != b"255":
        raise ValueError("not a P6 picture: %s" % path)
    width, height = map(int, size.split())
    return width, height, pixels


def main():
    before, after, mode = sys.argv[1:4]
    width, height, pixels = read_ppm(before)
    colors = {pixels[i:i + 3] for i in range(0, len(pixels), 3)}
    if "%dx%d" % (width, height) != mode:
        print("picture is %dx%d, expected %s" % (width, height, mode))
        return 1
    if tuple(pixels[:3]) == CARD_BORDER:
        print("the test card is still on screen")
        return 1
    if len(colors) < MIN_COLORS:
        print("only %d colours, no desktop" % len(colors))
        return 1
    if read_ppm(after)[2] == pixels:
        print("the picture does not follow the pointer")
        return 1
    print("%s, %d colours, the picture follows the pointer" % (mode, len(colors)))
    return 0


sys.exit(main())
