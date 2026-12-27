"""Picks the screen point the row click gate taps (tools/storelist/click.sh).

usage: clickpoint.py <row|below> <scale> <geom file> <rect dump> <window trace>
Prints "x y" in screen pixels, or "none" when the case has no such point.
row   = a blank spot of the first list row (right of its text, left of the buttons)
below = the empty list area under the last row, the counter-probe that must not open anything
"""
import re
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import check  # noqa: E402  (same folder; shares the geometry constants of the rect check)

ORIGIN = re.compile(r"wlib: text win=\d+ .* ax=(\d+) ay=(\d+)")
BLANK_SHARE = 0.6  # of the row width: past the name and description, before the category column
BELOW_GAP = 40  # dp under the last row


def window_origin(trace_path):
    """Screen position of the window content, from the last painted text."""
    found = None
    for line in open(trace_path, errors="replace"):
        m = ORIGIN.search(line)
        if m:
            found = (int(m.group(1)), int(m.group(2)))
    return found


def row_tiles(rects):
    tiles = [r for r in rects if check.near(r[5], check.ROW_H) and r[4] > 200]
    return sorted(tiles, key=lambda r: (r[3], r[2]))


def main():
    mode, scale, geom_path, rect_path, trace_path = sys.argv[1:6]
    scale = float(scale)
    origin = window_origin(trace_path)
    tiles = row_tiles(check.last_group(rect_path, scale))
    geom = check.GEOM.search(open(geom_path, errors="replace").read())
    if not origin or not tiles or not geom:
        print("none")
        return
    rows = int(geom.group(2))
    first, last = tiles[0], tiles[-1]
    if mode == "row":
        x, y = first[2] + first[4] * BLANK_SHARE, first[3] + first[5] / 2
    elif rows >= check.HITS:
        x, y = first[2] + first[4] * BLANK_SHARE, last[3] + last[5] + BELOW_GAP
    else:
        print("none")
        return
    print("%d %d" % (origin[0] + x * scale, origin[1] + y * scale))


if __name__ == "__main__":
    main()
