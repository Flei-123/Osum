#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Rewrites the shape tables of lib/cursor.fi from the outlines in tools/wm/cursor2.py.

  python3 -I tools/cursor/gen_tables.py [--check]

--check exits 1 when lib/cursor.fi is out of date (nothing is written).
"""
import os
import re
import sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, "..", "wm"))
import cursor2

PIXELS_PER_CACHED_SHAPE = 48 * 48 * 3   # MAXPX * MAXPX * 3 bytes
LIB_PATH = os.path.normpath(os.path.join(here, "..", "..", "lib", "cursor.fi"))


def tables():
    header, data = cursor2.board()
    head = []
    for (off, count, hot_x, hot_y) in header:
        assert off % 2 == 0 and off // 2 < 65536 and count < 256
        head += [(off // 2) & 255, (off // 2) >> 8, count, hot_x, hot_y]
    assert all(0 <= b <= 255 for b in data)
    return head, data


def escape(raw):
    return "".join("\\x%02x" % b for b in raw)


def rewrite(source):
    head, data = tables()
    shapes = len(cursor2.FORMEN)
    subs = [
        (r"const SHAPE_COUNT: u64 = \d+", "const SHAPE_COUNT: u64 = %d" % shapes),
        (r"static mut header: \[u8; \d+\] = \[0 as u8; \d+\]",
         "static mut header: [u8; %d] = [0 as u8; %d]" % (len(head), len(head))),
        (r"static mut points: \[u8; \d+\] = \[0 as u8; \d+\]",
         "static mut points: [u8; %d] = [0 as u8; %d]" % (len(data), len(data))),
        (r'var tk: \[u8; \d+\] = b"[^"]*"', 'var tk: [u8; %d] = b"%s"' % (len(head), escape(head))),
        (r'var tp: \[u8; \d+\] = b"[^"]*"', 'var tp: [u8; %d] = b"%s"' % (len(data), escape(data))),
        (r"while i < \d+ \{\n        header", "while i < %d {\n        header" % len(head)),
        (r"while i < \d+ \{\n        points", "while i < %d {\n        points" % len(data)),
        (r"static mut kcache: \[u8; \d+\] = \[0 as u8; \d+\]",
         "static mut kcache: [u8; %d] = [0 as u8; %d]" % ((shapes * PIXELS_PER_CACHED_SHAPE,) * 2)),
        (r"static mut kc_gr: \[u64; \d+\] = \[0 as u64; \d+\]",
         "static mut kc_gr: [u64; %d] = [0 as u64; %d]" % (shapes, shapes)),
    ]
    for pattern, replacement in subs:
        source, hits = re.subn(pattern, lambda _m, r=replacement: r, source, count=1)
        assert hits == 1, pattern
    return source


def main():
    old = open(LIB_PATH, encoding="utf-8").read()
    new = rewrite(old)
    if "--check" in sys.argv:
        return 0 if new == old else 1
    open(LIB_PATH, "w", encoding="utf-8").write(new)
    print("cursor.fi: %d shapes, %d point bytes" % (len(cursor2.FORMEN), len(tables()[1])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
