#!/usr/bin/env python3
import struct
import sys

MAGIC = b"OBL2"
DEFAULT_HEIGHT = 384
INK_THRESHOLD = 8
CROP_PAD = 1


def crop_square(image, box):
    from PIL import Image
    side = max(box[2] - box[0], box[3] - box[1]) + 2 * CROP_PAD
    cx = (box[0] + box[2]) // 2
    cy = (box[1] + box[3]) // 2
    left, top = cx - side // 2, cy - side // 2
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(image, (-left, -top))
    return canvas


def prepare(src):
    from PIL import Image
    image = Image.open(src).convert("RGBA")
    return crop_square(image, image.getchannel("A").point(lambda v: 255 if v > INK_THRESHOLD else 0).getbbox())


def convert(src, dst, height):
    from PIL import Image
    image = prepare(src)
    image = image.convert("RGBa")
    width = max(1, round(image.width * height / image.height))
    image = image.resize((width, height), Image.LANCZOS).convert("RGBA")
    with open(dst, "wb") as out:
        out.write(MAGIC + struct.pack("<II", width, height))
        out.write(image.tobytes())
    return width, height


def main(argv):
    if len(argv) < 3:
        sys.stderr.write("usage: mklogo.py <logo.png> <osboot.logo> [--height N]\n")
        return 2
    height = DEFAULT_HEIGHT
    rest = argv[3:]
    while rest:
        flag = rest.pop(0)
        if flag == "--height":
            height = int(rest.pop(0))
    width, height = convert(argv[1], argv[2], height)
    print("mklogo: %dx%d" % (width, height))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
