#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys
from pathlib import Path

from PIL import Image, ImageChops

BORDER_SCAN = 120
BG_TOLERANCE = 18
MIN_TOGGLE_GAP = 4


def load(path):
    return Image.open(path).convert("RGB")


def rect_of(serial, name):
    found = None
    for line in serial.splitlines():
        m = re.search(r"settings: rect name=%s x=\d+ y=\d+ w=(\d+) h=(\d+) ax=(\d+) ay=(\d+)" % name, line)
        if m:
            found = tuple(int(v) for v in m.groups())
    return found


def differs(a, b):
    return ImageChops.difference(a, b).getbbox() is not None


def close(p, q):
    return all(abs(p[i] - q[i]) <= BG_TOLERANCE for i in range(3))


def toggle_inside_card(img, rect):
    w, h, ax, ay = rect
    y = ay + h // 2
    bg = img.getpixel((max(ax - 6, 0), y))
    last_ink = None
    for x in range(ax, ax + w + 2):
        if x < img.width and not close(img.getpixel((x, y)), bg):
            last_ink = x
    if last_ink is None:
        return False, "no switch pixels at the toggle rectangle"
    border = None
    for x in range(ax + w, min(ax + w + BORDER_SCAN, img.width)):
        if not close(img.getpixel((x, y)), bg):
            border = x
            break
    if border is None:
        return False, "no card border right of the toggle within %d px" % BORDER_SCAN
    if border - last_ink < MIN_TOGGLE_GAP:
        return False, "toggle ends at %d, card border at %d" % (last_ink, border)
    return True, "toggle ends at %d, card border at %d" % (last_ink, border)


def main():
    root = Path(sys.argv[1])
    pages = sys.argv[2:]
    serial = (root / "serial.txt").read_text(errors="ignore")
    failed = 0
    shots = {}
    for page in pages:
        f = root / ("page_%s.ppm" % page)
        if not f.exists():
            print("FAIL no screenshot for page %s" % page)
            failed += 1
            continue
        shots[page] = load(f)
    prev = None
    for page in pages:
        img = shots.get(page)
        if img is None:
            continue
        if prev is not None and not differs(prev, img):
            print("FAIL page %s looks the same as the page before" % page)
            failed += 1
        prev = img
    before, after = root / "night_before.ppm", root / "night_after.ppm"
    rect = rect_of(serial, "dnight")
    if not before.exists() or not after.exists() or rect is None:
        print("FAIL night toggle screenshots or rectangle missing (rect=%s)" % (rect,))
        return 1
    b_img, a_img = load(before), load(after)
    good, why = toggle_inside_card(b_img, rect[:2] + rect[2:])
    print("%s toggle containment: %s" % ("OK  " if good else "FAIL", why))
    failed += 0 if good else 1
    w, h, ax, ay = rect
    box = (ax, ay, ax + w, ay + h)
    flipped = differs(b_img.crop(box), a_img.crop(box))
    print("%s toggle click changes the switch" % ("OK  " if flipped else "FAIL"))
    failed += 0 if flipped else 1
    print("OK   %d pages checked" % len(shots))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
