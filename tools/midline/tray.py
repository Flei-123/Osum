#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Vertical ink centre of every tray element against the bar mid-line.

usage: tray.py <shot.ppm> <serial.txt> [tolerance_px]
Reads `taskbar: geom` (bar rectangle) and the `taskbar: field <name> x= y= w= h=` lines, takes the pixels of each
field rectangle that differ from the field's median colour as ink (coloured pixels such as the notification badge are skipped), and prints `name centre_offset` (ink mid minus bar
mid, in px). The bar mid is that of the status island: the bar window is higher than the glass it shows. Exit 1 when one element is further off than the tolerance (default 1 px).
"""
import re
import sys

INK_DISTANCE = 90  # sum of channel differences from the median colour that counts as ink
BADGE_CHROMA = 40  # coloured pixels (the clock's notification badge) are no text ink: max-min channel above this is skipped


def load(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], data[at + 1:]


def is_ink(pixel, median):
    if max(pixel) - min(pixel) > BADGE_CHROMA:
        return False
    return sum(abs(a - b) for a, b in zip(pixel, median)) > INK_DISTANCE


def ink_rows(width, pix, x, y, w, h):
    px = [tuple(pix[((y + j) * width + x + i) * 3:((y + j) * width + x + i) * 3 + 3]) for j in range(h) for i in range(w)]
    median = tuple(sorted(c[k] for c in px)[len(px) // 2] for k in range(3))
    rows = [j for j in range(h) if any(is_ink(px[j * w + i], median) for i in range(w))]
    return rows


def main():
    shot, serial = sys.argv[1], sys.argv[2]
    tol = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
    text = open(serial, "rb").read().decode("latin-1")
    geom = re.search(r"taskbar: geom edge=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", text)
    width, pix = load(shot)
    bar_x, bar_y = int(geom.group(1)), int(geom.group(2))
    island = re.findall(r"taskbar: island 1 x=\d+ y=(\d+) w=\d+ h=(\d+)", text)[-1]
    bar_mid = int(island[0]) + int(island[1]) / 2.0
    worst = 0.0
    seen = {}
    for m in re.finditer(r"taskbar: field (\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", text):
        seen[m.group(1)] = tuple(int(v) for v in m.groups()[1:])
    for name, (x, y, w, h) in sorted(seen.items()):
        if w == 0 or h == 0 or name == "apps":
            continue
        # Field rectangles are bar-local, the picture is in screen coordinates.
        x, y = bar_x + x, bar_y + y
        rows = ink_rows(width, pix, x, y, w, h)
        if not rows:
            print("%s none" % name)
            continue
        off = y + (rows[0] + rows[-1] + 1) / 2.0 - bar_mid
        worst = max(worst, abs(off))
        print("%s %.1f" % (name, off))
    print("worst %.1f" % worst)
    sys.exit(0 if worst <= tol and seen else 1)


if __name__ == "__main__":
    main()
