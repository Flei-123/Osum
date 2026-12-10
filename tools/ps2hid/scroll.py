#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

VIEW = re.compile(rb"term: view (\d+) \| ?(\d+)")
ROW = re.compile(rb"term: row (\d+) \|(.*)")

ok = bad = 0


def check(cond, msg):
    global ok, bad
    if cond:
        ok += 1
    else:
        bad += 1
    print(("  OK    " if cond else "  FAIL  ") + msg)


def main():
    data = open(sys.argv[1], "rb").read()
    views = [(int(m.group(1)), int(m.group(2))) for m in VIEW.finditer(data)]
    offsets = [v[0] for v in views]
    check(bool(views), "view lines present (%d)" % len(views))
    check(any(v[1] >= 30 for v in views), "scrollback holds the marker lines (max %d)" % max([v[1] for v in views] or [0]))
    check(any(0 < o < 30 for o in offsets), "wheel up moved the view into history")
    check(any(o >= 30 for o in offsets), "wheel far up reached deep history (max %d)" % max(offsets or [0]))
    first = next((i for i, o in enumerate(offsets) if o > 0), None)
    check(first is not None and 0 in offsets[first:], "wheel down returned to the live view")
    check(any(ROW.search(l) and b"sbmark-" in l for l in data.splitlines()), "marker rows are in the grid")
    print("  %d ok, %d fail" % (ok, bad))
    return 1 if bad else 0


sys.exit(main())
