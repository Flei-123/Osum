#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

TOLERANCE = 3
RECT = r"%s: rect id=(\d+) kind=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)"


def last_rects(lines, app):
    pattern = re.compile(RECT % app)
    latest = {}
    for line in lines:
        found = pattern.search(line)
        if found:
            ident, kind, x, y, w, h = map(int, found.groups())
            latest[ident] = (kind, x, y, w, h)
    return latest


def evaluate(rects, width, height, app):
    results = []
    if not rects:
        return [(False, "no rectangles reported")]
    outside = [i for i, (_, x, y, w, h) in rects.items() if x + w > width or y + h > height]
    results.append((not outside, "every rectangle inside the %dx%d screen (outside: %s)" % (width, height, outside)))
    left = min(x for _, x, _, _, _ in rects.values())
    right_gap = width - max(x + w for _, x, _, w, _ in rects.values())
    bottom_gap = height - max(y + h for _, _, y, _, h in rects.values())
    results.append((abs(right_gap - bottom_gap) <= TOLERANCE, "right margin %d == bottom margin %d" % (right_gap, bottom_gap)))
    if app == "glogin":
        results.append((abs(right_gap - left) <= TOLERANCE, "right margin %d == left margin %d" % (right_gap, left)))
    entries = [(x, w) for k, x, _, w, _ in rects.values() if k == 4]
    if entries:
        x, w = entries[-1]
        group_left = x
        group_right = max(rx + rw for _, rx, ry, rw, _ in rects.values() if ry == min(ry2 for k2, _, ry2, _, _ in rects.values() if k2 == 4))
        centre = (group_left + group_right) // 2
        results.append((abs(centre - width // 2) <= TOLERANCE, "entry row centre %d == screen centre %d" % (centre, width // 2)))
    else:
        results.append((False, "no entry rectangle"))
    return results


def selftest(rects, width, height, app):
    skewed = {i: (k, x * 3 // 4, y * 3 // 4, w * 3 // 4, h * 3 // 4) for i, (k, x, y, w, h) in rects.items()}
    return any(not good for good, _ in evaluate(skewed, width, height, app))


def main():
    serial, app, width, height = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
    lines = open(serial, errors="replace").read().splitlines()
    rects = last_rects(lines, app)
    failed = 0
    for good, text in evaluate(rects, width, height, app):
        print(("  OK    " if good else "  FAIL  ") + text)
        failed += 0 if good else 1
    caught = selftest(rects, width, height, app) if rects else False
    print(("  OK    " if caught else "  FAIL  ") + "self-test: a 3/4 scaled layout is reported wrong")
    failed += 0 if caught else 1
    sys.exit(1 if failed else 0)


main()
