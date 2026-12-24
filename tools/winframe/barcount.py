#!/usr/bin/env python3
"""barcount.py <screen.ppm> <rrggbb>...: prints "<colour> bars=<n> strip=<0|1> frame=<0|1>" per window.

A window is found by its fill colour. Its own strip is the dark band directly above that colour; a server frame is
anything that is not desktop above the client's buffer."""
import sys

from PIL import Image

STRIP_RGB = (16, 16, 16)
STRIP_H = 24
# Inside the server title bar (which is at least 20 px high at scale 100).
ABOVE_PX = 8
TOLERANCE = 6


def near(a, b):
    return max(abs(x - y) for x, y in zip(a, b)) <= TOLERANCE


def top_left_of(pixels, size, rgb):
    for y in range(size[1]):
        for x in range(size[0]):
            if pixels[x, y] == rgb:
                return x, y
    return None


def main():
    image = Image.open(sys.argv[1]).convert("RGB")
    pixels = image.load()
    for name in sys.argv[2:]:
        rgb = tuple(bytes.fromhex(name))
        found = top_left_of(pixels, image.size, rgb)
        if found is None:
            print(f"{name} missing")
            continue
        x, top = found[0] + 40, found[1]
        strip = int(top >= STRIP_H and near(pixels[x, top - STRIP_H // 2], STRIP_RGB))
        buffer_top = top - STRIP_H * strip
        desktop = pixels[x, image.size[1] - 3]
        frame = int(buffer_top >= ABOVE_PX and not near(pixels[x, buffer_top - ABOVE_PX], desktop))
        print(f"{name} bars={strip + frame} strip={strip} frame={frame}")


if __name__ == "__main__":
    main()
