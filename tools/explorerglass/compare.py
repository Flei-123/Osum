"""Share of the window's pixels that are at most LIMIT of 255 away from the design, per picture.

compare.py SHOT DESIGN SHEET prints `<share> %` and writes SHEET: design, machine and difference below each other."""
import sys

import numpy as np
from PIL import Image

WINDOW = (250, 58, 250 + 1420, 58 + 884)
LIMIT = 8


def window(path):
    picture = Image.open(path).convert("RGB")
    return picture.crop(WINDOW) if picture.width == 1920 else picture


def main():
    shot, design = window(sys.argv[1]), window(sys.argv[2])
    away = np.abs(np.asarray(shot, int) - np.asarray(design, int)).max(axis=2)
    print(f"{100 * (away <= LIMIT).mean():.1f} %")
    sheet = Image.new("RGB", (shot.width, shot.height * 3))
    for n, part in enumerate((design, shot, Image.fromarray(np.clip(away * 4, 0, 255).astype("uint8")).convert("RGB"))):
        sheet.paste(part, (0, n * shot.height))
    sheet.save(sys.argv[3])


main()
