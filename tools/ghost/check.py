#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judge for tools/ghost/run.sh: compares screenshots around the drag end point.

usage: check.py <dir with 00-control 10-hold 30-esc 40-released .ppm> [counter]
`counter` swaps the held picture for the control picture: the "ghost visible" check must then fail.
"""
import sys

# Region right/below the pointer tip (600,850) where the ghost sits (offset one UI unit, up to ~14 units wide).
REGION = (606, 856, 1000, 920)
MIN_CHANGED_PIXELS = 400


def read_ppm(path):
    data = open(path, "rb").read()
    parts = data.split(None, 4)
    width, height = int(parts[1]), int(parts[2])
    return width, height, data[len(data) - width * height * 3:]


def region_diff(a, b):
    wa, _ha, pa = a
    wb, _hb, pb = b
    x0, y0, x1, y1 = REGION
    changed = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            i = (y * wa + x) * 3
            j = (y * wb + x) * 3
            if abs(pa[i] - pb[j]) + abs(pa[i + 1] - pb[j + 1]) + abs(pa[i + 2] - pb[j + 2]) > 24:
                changed += 1
    return changed


def main(folder, counter):
    pics = {n: read_ppm("%s/%s.ppm" % (folder, n)) for n in ("00-control", "10-hold", "30-esc", "40-released")}
    held = pics["00-control"] if counter else pics["10-hold"]
    bad = 0

    def check(ok, msg):
        nonlocal bad
        print(("  OK    " if ok else "  FAIL  ") + msg)
        bad += 0 if ok else 1

    shown = region_diff(held, pics["00-control"])
    check(shown >= MIN_CHANGED_PIXELS, "ghost visible while a file drag is held (%d changed pixels vs control)" % shown)
    after_esc = region_diff(pics["30-esc"], pics["00-control"])
    check(after_esc < MIN_CHANGED_PIXELS // 4, "ghost gone after Esc with the button still down (%d changed pixels)" % after_esc)
    after_drop = region_diff(pics["40-released"], pics["00-control"])
    check(after_drop < MIN_CHANGED_PIXELS // 4, "ghost gone after release (%d changed pixels)" % after_drop)
    print("GHOST: %s" % ("FAIL %d" % bad if bad else "OK"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], len(sys.argv) > 2 and sys.argv[2] == "counter"))
