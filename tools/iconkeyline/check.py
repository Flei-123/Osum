#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "svg"))
import keyline
from PIL import Image

MAX_CENTER_DEVIATION = 1.0
AREA_BAND = 0.15
EDGE_SLACK_PX = 2
SIZES = ("symbol.osym", "symbol44.osym", "symbol64.osym")


def load(path):
    data = open(path, "rb").read()
    size = int.from_bytes(data[4:8], "little")
    return size, Image.frombuffer("RGBA", (size, size), data[12:], "raw", "BGRA").getchannel("A")


def bundle_dirs(root):
    for line in open(os.path.join(root, "tools/svg/apps.tsv"), encoding="ascii").read().splitlines():
        folder = os.path.join(root, line.split("\t")[5])
        if line.strip() and os.path.isdir(folder):
            yield os.path.basename(folder), folder


def check_icon(name, path, fails):
    size, alpha = load(path)
    box = keyline.ink_box(alpha, size)
    if box is None:
        fails.append("%s %s: no visible pixels" % (name, os.path.basename(path)))
        return None
    x0, y0, x1, y1 = box
    width, height = x1 - x0, y1 - y0
    cls = keyline.form_class(width, height, keyline.corner_ink(alpha, box))
    dev = max(abs((x0 + x1) / 2 - size / 2), abs((y0 + y1) / 2 - size / 2))
    want = keyline.CLASS_AREA[cls] / keyline.CANVAS ** 2
    share = width * height / size ** 2
    cap = keyline.LONG_SIDE_CAP / keyline.CANVAS * size + EDGE_SLACK_PX
    if dev > MAX_CENTER_DEVIATION * size / keyline.CANVAS:
        fails.append("%s %s: ink centre off by %.1f px" % (name, os.path.basename(path), dev))
    if max(width, height) > cap:
        fails.append("%s %s: long side %d over the keyline cap" % (name, os.path.basename(path), max(width, height)))
    return cls, share, want


def check_class_band(rows, fails):
    for name, cls, share, want in rows:
        if share < want * (1 - AREA_BAND):
            fails.append("%s: %s class area share %.3f under the band around %.3f" % (name, cls, share, want))
        if share > want * (1 + AREA_BAND):
            fails.append("%s: %s class area share %.3f over the band around %.3f" % (name, cls, share, want))


def main(root):
    fails = []
    rows = []
    count = 0
    for name, folder in bundle_dirs(root):
        for file in SIZES:
            path = os.path.join(folder, file)
            if not os.path.isfile(path):
                continue
            count += 1
            got = check_icon(name, path, fails)
            if got and file == "symbol.osym":
                rows.append((name,) + got)
    check_class_band(rows, fails)
    for line in fails:
        print("FAIL " + line)
    print("KEYLINE: %d bitmaps, %d icons classed, %d failed" % (count, len(rows), len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
