#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "termr3"))
from rows import dumps, grid_size

REMNANT = re.compile(r"\[[0-9;?]*[A-Za-z]")


def main(path):
    bad = 0
    saw_editor = False
    ds = dumps(path)
    cols, rows = grid_size(path)
    print("window grid: %d columns x %d rows" % (cols, rows))
    print("%d dump(s) of the window" % len(ds))
    for n, d in enumerate(ds):
        raw = [(r, t) for r, t in d if REMNANT.search(t)]
        ed = any("^O Write" in t for r, t in d)
        if ed:
            saw_editor = True
            print("EDITOR-SCREEN dump %d (%d rows)" % (n, len(d)))
            hrow = max(r for r, t in d if "^O Write" in t)
            last = max(r for r, t in d)
            if rows and not (rows - 2 <= hrow <= rows - 1):
                print("SIZE dump %d: the help line stands on row %d, the window has %d rows" % (n, hrow, rows))
                bad += 1
            if rows and last > rows - 1:
                print("SIZE dump %d: a row %d beyond the window" % (n, last))
                bad += 1
            for r, t in d:
                if cols and len(t.rstrip()) > cols:
                    print("SIZE dump %d row %d: %d characters in a window of %d columns" % (n, r, len(t.rstrip()), cols))
                    bad += 1
        for r, t in raw:
            print("RAW dump %d row %d: %s" % (n, r, t[:100]))
            bad += 1
    if not saw_editor:
        print("no dump shows the editor (`^O Write`)")
        return 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
