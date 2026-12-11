#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

STEP = 120
HOME_STEPS = 12


def field(line, key):
    m = re.search(r" %s=(\d+)" % key, line)
    if not m:
        sys.exit("hoverpos: %s missing in the layout line" % key)
    return int(m.group(1))


def chunks(total):
    while total > 0:
        part = min(total, STEP)
        yield part
        total -= part


line, button = sys.argv[1], sys.argv[2]
x = field(line, button) + field(line, "bw") // 2
y = field(line, "btn") + field(line, "bh") // 2
for _ in range(HOME_STEPS):
    print("mouse_move -%d -%d" % (STEP, STEP))
xs, ys = list(chunks(x)), list(chunks(y))
for i in range(max(len(xs), len(ys))):
    print("mouse_move %d %d" % (xs[i] if i < len(xs) else 0, ys[i] if i < len(ys) else 0))
