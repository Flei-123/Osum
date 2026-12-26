# SPDX-License-Identifier: GPL-2.0-only
"""check.py <outdir>: the places are headings and places only, the back button is flat, the address bar is a filled field."""
import re
import sys

from PIL import Image

BACK, SEARCH = 4, 29
CORNER = 4        # inside a button box, beside its glyph
BESIDE_SEARCH = 60   # left of the search field: the bare end of the address bar, which is as high
FIELD_INSET = 3      # inside the field, above its text
GAP = 4           # from the element to the bare window beside it
FLAT = 8          # glass under a button differs a little from the glass beside it
FILLED = 8


def rects(serial):
    found = re.findall(r"explorer: rect id=(\d+) kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", serial)
    return {int(r[0]): tuple(int(v) for v in r[1:]) for r in found}


def origin(serial):
    x, y = (int(v) for v in re.findall(r"explorer: geom x=(\d+) y=(\d+)", serial)[-1])
    frame = re.findall(r"wm: fen i=\d+ id=\d+ x=%d y=%d [^\n]*? fr=(\d+)" % (x, y), serial)
    inset = int(frame[-1]) if frame else 1
    return x + inset, y + inset


def distance(a, b):
    return max(abs(p - q) for p, q in zip(a, b))


def main():
    out = sys.argv[1]
    serial = open(out + "/serial.txt", "rb").read().decode("latin-1")
    rows = re.findall(r"explorer: navrows ([a-z]+)", serial)
    rows = rows[0] if rows else ""
    checks = [
        ("navigation rows are only headings and places", rows != "" and set(rows) <= {"h", "p"}),
        ("first navigation row is a place, not a heading", rows[:1] == "p"),
    ]
    box = rects(serial)
    if BACK in box and SEARCH in box:
        img = Image.open(out + "/01-explorer.ppm").convert("RGB")
        ox, oy = origin(serial)
        x, y, w, h = box[BACK]
        inside = img.getpixel((ox + x + CORNER, oy + y + h // 2))
        beside = img.getpixel((ox + x - GAP, oy + y + h // 2))
        checks.append(("back button has no box at rest", distance(inside, beside) <= FLAT))
        x, y, w, h = box[SEARCH]
        at = ox + x - BESIDE_SEARCH
        filled = distance(img.getpixel((at, oy + y + FIELD_INSET)), img.getpixel((at, oy + y - GAP)))
        checks.append(("address bar is a filled field", filled >= FILLED))
    else:
        checks.append(("the header names its elements", False))
    for name, ok in checks:
        print("  %s  %s" % ("OK  " if ok else "FAIL", name))
    sys.exit(0 if all(ok for _, ok in checks) else 1)


main()
