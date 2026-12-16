#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Usage: check.py <serial.txt> shapes|arrow
# Reads the `wm: form=N x=X y=Y` lines (one per change of the pointer shape, see kernel/ui/wm/wmcursor.fi) and
# demands that the pointer took the expected form inside each screen rectangle of the Certus window (see drive.txt).
import re
import sys

# name, form number (lib/cursor.fi F_*), screen rectangle x0 y0 x1 y1
REGIONS = [
    ("page link", 2, (10, 100, 390, 212)),
    ("page text field", 1, (10, 220, 590, 282)),
    ("css cursor:wait", 8, (10, 290, 390, 402)),
    ("css cursor:not-allowed", 9, (10, 410, 390, 522)),
    ("css cursor:ew-resize", 3, (10, 530, 390, 642)),
    ("css cursor:crosshair", 12, (630, 110, 900, 210)),
    ("css cursor:grab", 13, (630, 230, 900, 330)),
    ("css cursor:help", 15, (630, 350, 900, 450)),
    ("address bar", 1, (140, 64, 900, 88)),
    ("toolbar button", 2, (12, 64, 36, 88)),
]

mode = sys.argv[2]
lines = re.findall(r"wm: form=(\d+) x=(\d+) y=(\d+)", open(sys.argv[1], errors="replace").read())
fails = 0
for name, form, (x0, y0, x1, y1) in REGIONS:
    seen = any(int(f) == form and x0 <= int(x) <= x1 and y0 <= int(y) <= y1 for f, x, y in lines)
    wanted = seen if mode == "shapes" else not seen
    print(("  OK    " if wanted else "  FAIL  ") + "%s: form %d %s" % (name, form, "taken" if mode == "shapes" else "never taken without shapes"))
    fails += 0 if wanted else 1
print("CERTUSCURSOR %s: %d form lines, %d failed" % (mode, len(lines), fails))
sys.exit(1 if fails else 0)
