#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import importlib.util
import os
import re
import sys
from collections import Counter

from PIL import Image

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("glascheck", os.path.join(here, "..", "themestore", "glascheck.py"))
gc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gc)


OPENED = re.compile(r"^wlib: win id=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+) cx=(\d+) cy=(\d+)", re.M)


def app_origin(log):
    """Client origin of the last window with a title bar: texts of the taskbar and the start menu carry another one."""
    framed = [f[4:] for f in OPENED.findall(log) if int(f[5]) > int(f[1])]
    return framed[-1] if framed else None


def main(low, serial, full):
    a = Image.open(low).convert("RGB")
    b = Image.open(full).convert("RGB")
    if a.size != b.size:
        print("size mismatch", a.size, b.size)
        return 1
    roh = open(serial, "rb").read().decode("latin1")
    origin = app_origin(roh)
    if origin is None:
        print("no window with a title bar in the recording")
        return 1
    f = re.findall(r"wlib: font ui px=(\d+) asc=(\d+) h=(\d+)", roh)
    asc, desc = (int(f[-1][1]), int(f[-1][2]) - int(f[-1][1])) if f else (16, 6)
    rows = [m for m in (gc.FENSTERTEXT.search(ln) for ln in roh.splitlines()) if m and m.group(8, 9) == origin]
    if not rows:
        print("disk NO caption in the recording")
        return 1
    win = Counter(int(m.group(1)) for m in rows).most_common(1)[0][0]
    last_2 = {}
    for m in rows:
        if int(m.group(1)) == win and m.group(10).strip():
            last_2[(m.group(2), m.group(10))] = m
    labels = halo = halo_same = ground = ground_diff = corner = corner_diff = 0
    for m in last_2.values():
        x0 = int(m.group(8)) + int(m.group(3))
        y0 = int(m.group(9)) + int(m.group(4)) - asc
        x1 = min(x0 + int(m.group(7)), b.size[0])
        y1 = min(int(m.group(9)) + int(m.group(4)) + desc, b.size[1])
        if x0 >= x1 or y0 >= y1 or x0 < 0 or y0 < 0:
            continue
        pts = [(x, y) for y in range(y0, y1) for x in range(x0, x1)]
        bgc = Counter(b.getpixel(p) for p in pts).most_common(1)[0][0]
        ink = set(p for p in pts if b.getpixel(p) != bgc)
        if not ink:
            continue
        labels += 1
        corner += 1
        corner_diff += int(a.getpixel((x0, y0)) != b.getpixel((x0, y0)))
        for p in pts:
            near = any((p[0] + dx, p[1] + dy) in ink for dx in range(-2, 3) for dy in range(-2, 3))
            same = a.getpixel(p) == b.getpixel(p)
            if near:
                halo += 1
                halo_same += int(same)
            else:
                ground += 1
                ground_diff += int(not same)
    print("labels=%d halo=%d halo_same=%d ground=%d ground_diff=%d corner=%d corner_diff=%d"
          % (labels, halo, halo_same, ground, ground_diff, corner, corner_diff))
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:4]))
