#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys


def field(line, key):
    m = re.search(r" %s=(\d+)" % key, line)
    if not m:
        sys.exit("hoverpos: %s missing in the layout line" % key)
    return int(m.group(1))


line, button = sys.argv[1], sys.argv[2]
x = field(line, button) + field(line, "bw") // 2
y = field(line, "btn") + field(line, "bh") // 2
print("%d %d" % (x, y))
