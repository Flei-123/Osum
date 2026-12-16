#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""wallpaper.py <screendump> -- exit 0 if the desktop area shows a painted wallpaper.

The desktop area (everything above the taskbar) must hold more than MIN_COLORS
distinct colours; a blank desktop is one flat fill (a handful of colours).
"""
import sys

from PIL import Image

TASKBAR_HEIGHT = 48
MIN_COLORS = 1000


def desktop_colors(path):
    img = Image.open(path).convert('RGB')
    width, height = img.size
    area = img.crop((0, 0, width, max(1, height - TASKBAR_HEIGHT)))
    colors = area.getcolors(maxcolors=width * height)
    return len(colors) if colors else 0


def main(argv):
    if len(argv) != 2:
        print('usage: wallpaper.py <screendump>', file=sys.stderr)
        return 2
    try:
        count = desktop_colors(argv[1])
    except OSError as err:
        print('wallpaper: cannot read %s: %s' % (argv[1], err))
        return 1
    print('wallpaper: %d colours in the desktop area (need > %d)' % (count, MIN_COLORS))
    return 0 if count > MIN_COLORS else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
