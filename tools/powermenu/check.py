# SPDX-License-Identifier: GPL-2.0-only
# tools/powermenu/check.py <serial.txt> [--expect-fail]: the power popup stands on the power button.
import re
import sys

EDGE_TOLERANCE = 2   # px, right edges of popup and button
MAX_GAP = 12         # px, popup bottom may not float far above the button


def main(path):
    text = open(path, "rb").read().decode("latin1")
    m = re.search(r"launcher: power open mx=(\d+) my=(\d+) mw=(\d+) mh=(\d+) bx=(\d+) by=(\d+) bw=(\d+)", text)
    if not m:
        print("no geometry report")
        return 1
    mx, my, mw, mh, bx, by, bw = map(int, m.groups())
    errs = []
    if abs((mx + mw) - (bx + bw)) > EDGE_TOLERANCE:
        errs.append("right edges differ: popup %d, button %d" % (mx + mw, bx + bw))
    if my + mh > by:
        errs.append("popup bottom %d is below the button top %d" % (my + mh, by))
    if by - (my + mh) > MAX_GAP:
        errs.append("popup floats %d px above the button" % (by - (my + mh)))
    print("popup %d,%d %dx%d button %d,%d w=%d" % (mx, my, mw, mh, bx, by, bw))
    for e in errs:
        print("  " + e)
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
