#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "termr3"))
from rows import dumps, SIZE, read_lines

grids = [(int(m.group(1)), int(m.group(2))) for m in map(SIZE.search, read_lines(sys.argv[1])) if m]
print("grids seen:", grids[-4:])
helps = [d for d in dumps(sys.argv[1]) if any("^O Write" in t for _, t in d)]
if not helps or not grids:
    print("no editor dump")
    sys.exit(1)
last = helps[-1]
row = [r for r, t in last if "^O Write" in t][0]
rows = max(r for r, _ in last) + 1
print("help line on row %d of %d" % (row, rows), "grid rows", grids[-1][1])
sys.exit(0 if row >= grids[-1][1] - 2 and grids[-1][1] > 20 else 1)
