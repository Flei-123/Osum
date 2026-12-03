#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

from PIL import Image

TOLERANCE = 6
INSET = 14


def field(line, key):
    m = re.search(r" %s=(\d+)" % key, line)
    if not m:
        sys.exit("hoverpix: %s missing in the layout line" % key)
    return int(m.group(1))


root, line = sys.argv[1], sys.argv[2]
k = field(line, "k")
x = field(line, "yes") + INSET * k
y = field(line, "btn") + field(line, "bh") // 2
normal = Image.open("%s/8-remote-up.png" % root).convert("RGB").load()[x, y]
hover = Image.open("%s/8h-hover.png" % root).convert("RGB").load()[x, y]
print("normal %s hover %s" % (normal, hover))
differs = max(abs(a - b) for a, b in zip(normal, hover)) > TOLERANCE
print("HOVER-OK" if differs else "HOVER-FAIL")
sys.exit(0 if differs else 1)
