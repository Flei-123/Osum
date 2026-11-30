import sys

from PIL import Image, ImageChops


def differing_pixels(a_path, b_path):
    a = Image.open(a_path).convert("RGB")
    b = Image.open(b_path).convert("RGB")
    if a.size != b.size:
        return a.size[0] * a.size[1]
    diff = ImageChops.difference(a, b).convert("L")
    return sum(diff.histogram()[1:])


print(differing_pixels(sys.argv[1], sys.argv[2]))
