#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""r53: after every drop, everything outside the window must look like it did before the first grab.

usage: trail_check.py <eh6 outdir> <drive log>
exit 0 = clean, 1 = a drag left pixels behind, 2 = nothing to measure
"""
import re
import sys

from check import read_ppm

TOL = 6
EDGE = 2            # frame anti-aliasing just outside the window rectangle
POINTER = 48        # the pointer is painted around the reported drag point
TASKBAR = 150       # the bar (clock, task entry) changes on its own at the bottom
WIDGETS_W = 190     # so do the desktop widgets (clock, RAM, CPU) in the top right corner
WIDGETS_H = 160
DIRT_LIMIT = 40     # single blinking pixels are not a ghost


def inside(x, y, rect):
    rx, ry, rw, rh = rect
    return rx - EDGE <= x < rx + rw + EDGE and ry - EDGE <= y < ry + rh + EDGE


def dirt(ref, now, rects, points):
    w, h, a = ref
    b = now[2]
    found = []
    for y in range(0, h - TASKBAR):
        row = y * w * 3
        if a[row:row + w * 3] == b[row:row + w * 3]:
            continue
        for x in range(w):
            o = row + x * 3
            if max(abs(a[o + i] - b[o + i]) for i in range(3)) <= TOL:
                continue
            if x >= w - WIDGETS_W and y < WIDGETS_H:
                continue
            if any(inside(x, y, r) for r in rects):
                continue
            if any(abs(x - px) < POINTER and abs(y - py) < POINTER for px, py in points):
                continue
            found.append((x, y))
    return found


def box(found):
    xs, ys = [p[0] for p in found], [p[1] for p in found]
    return "x %d..%d y %d..%d" % (min(xs), max(xs), min(ys), max(ys))


def signed(text):
    """The kernel prints coordinates as u64; left of the screen they are huge."""
    n = int(text)
    return n - (1 << 64) if n >= 1 << 63 else n


def main():
    out, log = sys.argv[1], open(sys.argv[2], errors="replace").read()
    serial = open(out + "/serial.txt", errors="replace").read()
    starts = [tuple(map(int, m)) for m in re.findall(r"schleppfoto: geom (-?\d+),(-?\d+) (\d+)x(\d+)", log)]
    drops = [tuple(map(signed, m)) for m in re.findall(r"wm: abgelegt id=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", serial)]
    shots = re.findall(r"schleppfoto: (\w+)-(\w+) (\d+) (\d+) (\w+)", log)
    if not starts or len(drops) < len(starts):
        print("nothing to measure: %d drags, %d drops" % (len(starts), len(drops)))
        return 2
    ref = read_ppm(out + "/" + "%s-%s.ppm" % shots[0][:2])
    first = (int(shots[0][2]), int(shots[0][3]))
    dirty, seen_held = 0, 0
    for k, prefix in enumerate(dict.fromkeys(s[0] for s in shots)):
        mine = [s for s in shots if s[0] == prefix]
        end = mine[-1]
        rects = [starts[0], drops[k]]
        points = [first, (int(end[2]), int(end[3]))]
        left = dirt(ref, read_ppm("%s/%s-%s.ppm" % (out, end[0], end[1])), rects, points)
        if len(left) > DIRT_LIMIT:
            dirty += 1
            print("drag %s: DIRTY %d px at %s (window %s)" % (prefix, len(left), box(left), drops[k]))
        else:
            print("drag %s: clean (%d px)" % (prefix, len(left)))
        # Counter-proof: the held, lifted picture reaches past the window, so the comparison must see it.
        held = [s for s in mine if s[4] == "drag"][-1]
        rects = [starts[0], drops[k]]
        points = [first, (int(held[2]), int(held[3]))]
        seen_held += len(dirt(ref, read_ppm("%s/%s-%s.ppm" % (out, held[0], held[1])), rects, points)) > DIRT_LIMIT
    if not seen_held:
        print("counter-proof failed: no held picture reaches past the window, the check is blind")
        return 2
    return 1 if dirty else 0


if __name__ == "__main__":
    sys.exit(main())
