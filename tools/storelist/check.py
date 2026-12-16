"""Checks the rects of the store window in the list view (tools/storelist/run.sh).

usage: check.py <res> <scale> <size WxH in pixels> <geom file> <rect dump>
Prints OK/FAIL/INFO lines; the gate turns them into pass/fail.
The geometry constants mirror kernel/user/storegeom.fi (all in dp).
"""
import re
import sys

RECT = re.compile(r"rect id=(\d+) kind=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
GEOM = re.compile(r"geom cols=(\d+) rows=(\d+) width=(\d+) height=(\d+)")
HITS = 2  # packages the gate catalog offers
FRAME_W = 124  # nav column + gaps + frame, storegeom NAV_COLUMN_W + SIDE_GAP + FRAME_W
COLUMN_PAD = 32
FRAME_H = 8
GRID_OVERHEAD = 236
LIST_HEADER_H = 28
COLUMN_GAP = 12
ROW_H = 48
ROW_GAP = 4
CARD_PAD = 6  # free space right of the action buttons; the tile itself fills the whole card
TILE_H = ROW_H
SCROLL_LANE = 12  # room for the scroll bar of the list pane
ACTION_W = 150
ACTION_GAP = 8
CAT_W = 120
SIZE_W = 72
CAT_MIN_TILE_W = 440
TOGGLE = 32
MAX_SLOTS = 20
SLACK = 2.0


def last_group(path, scale):
    """The final complete dump: the rects after the last id reset, in dp."""
    groups, prev = [], -1
    for line in open(path, errors="replace"):
        m = RECT.search(line)
        if not m:
            continue
        values = [int(v) for v in m.groups()]
        if values[0] <= prev or not groups:
            groups.append([])
        prev = values[0]
        groups[-1].append((values[0], values[1]) + tuple(v / scale for v in values[2:]))
    return max(groups, key=len) if groups else []


def near(a, b, slack=SLACK):
    return abs(a - b) <= slack


def where(rects, w, h):
    return [r for r in rects if near(r[4], w) and near(r[5], h)]


def main():
    res, scale, size, geom_path, rect_path = sys.argv[1:6]
    scale = float(scale)
    want_w, want_h = (int(v) for v in size.split("x"))
    geom = GEOM.search(open(geom_path, errors="replace").read())
    rects = last_group(rect_path, scale)
    if not geom or not rects:
        print("FAIL no geometry or rect dump (geom=%s rects=%d)" % (bool(geom), len(rects)))
        return
    cols, rows, width, height = (int(v) for v in geom.groups())
    print("INFO res %s scale %s size %s geom cols=%d rows=%d width=%d height=%d rects=%d" % (res, scale, size, cols, rows, width, height, len(rects)))
    print(("OK" if near(width, want_w / scale, 8) and near(height, want_h / scale, 8) else "FAIL") + " the window took the requested size (%dx%d dp)" % (width, height))
    print(("OK" if cols == 1 else "FAIL") + " the list view is one column (cols=%d)" % cols)
    side_w = width - FRAME_W - COLUMN_PAD
    card_w = side_w - SCROLL_LANE
    tile_w = card_w - CARD_PAD - ACTION_GAP - ACTION_W
    cat_w = CAT_W if tile_w >= CAT_MIN_TILE_W else 0
    avail = max(0, height - FRAME_H - GRID_OVERHEAD - LIST_HEADER_H - COLUMN_GAP)
    exp_rows = max(1, min(MAX_SLOTS, (avail + ROW_GAP) // (ROW_H + ROW_GAP)))
    print(("OK" if rows == exp_rows else "FAIL") + " rows follow the height: %d (expected %d)" % (rows, exp_rows))

    tiles = sorted(where(rects, tile_w, TILE_H), key=lambda r: r[3])
    shown = HITS
    print(("OK" if len(tiles) == shown else "FAIL") + " all %d program rows are built, no pages (%d dp x %d dp, found %d)" % (shown, tile_w, TILE_H, len(tiles)))
    actions = sorted(where(rects, ACTION_W, 28), key=lambda r: r[3])
    print(("OK" if len(actions) == shown else "FAIL") + " one 150 dp action button per row (found %d)" % len(actions))
    if not tiles:
        return
    card_left = tiles[0][2]
    card_right = card_left + card_w
    gaps = [tiles[i + 1][3] - (tiles[i][3] + TILE_H) for i in range(len(tiles) - 1)]
    print(("OK" if all(near(g, ROW_GAP) for g in gaps) else "FAIL") + " rows do not overlap and keep a 4 dp gap between cards (gaps %s)" % gaps)
    aligned = all(near(a[2], t[2] + tile_w + ACTION_GAP) and a[3] >= t[3] - 2 and a[3] + a[5] <= t[3] + t[5] + 2 for a, t in zip(actions, tiles))
    print(("OK" if aligned else "FAIL") + " each action button sits right of its row inside the row height")
    print(("OK" if all(near(a[2] + a[4] + CARD_PAD, card_right) for a in actions) else "FAIL") + " the action buttons end at the card edge")

    head_y = tiles[0][3] - COLUMN_GAP - LIST_HEADER_H
    heads = [r for r in rects if near(r[5], LIST_HEADER_H) and near(r[3], head_y)]
    want_heads = 3 if cat_w else 2
    print(("OK" if len(heads) == want_heads else "FAIL") + " the sort header has %d cells (found %d)" % (want_heads, len(heads)))
    if heads:
        print(("OK" if near(min(h[2] for h in heads), tiles[0][2]) and near(max(h[2] + h[4] for h in heads), tiles[0][2] + tile_w) else "FAIL") + " the header columns span exactly the row tile")
    toggles = sorted(where(rects, TOGGLE, TOGGLE), key=lambda r: r[2])
    print(("OK" if len(toggles) >= 2 else "FAIL") + " the two view buttons are there")
    if len(toggles) >= 2:
        pair = toggles[-2:]
        print(("OK" if pair[1][2] + pair[1][4] <= card_left + side_w + SLACK and pair[1][2] + pair[1][4] >= card_left + side_w - 2 * SLACK else "FAIL") + " the view buttons end at the right edge of the content (x=%.0f, edge %.0f)" % (pair[1][2] + pair[1][4], card_left + side_w))
    # Rows below the pane's bottom edge are clipped by its viewport, so only chrome has to stay inside the window.
    outside = [r for r in rects if r[3] < tiles[0][3] and (r[2] + r[4] > width + SLACK or r[3] + r[5] > height + SLACK)]
    print(("OK" if not outside else "FAIL") + " nothing sticks out of the window (%d rects outside)" % len(outside))
    if rows < HITS:
        below = [t for t in tiles if t[3] + TILE_H > tiles[0][3] + avail + SLACK]
        print(("OK" if below else "FAIL") + " more programs than rows: the rest is reached by scrolling (%d rows below the pane)" % len(below))
    print(("OK" if not [r for r in rects if near(r[5], 30, 0.5) and near(r[4], 120, 0.5)] else "FAIL") + " no pager is built")


if __name__ == "__main__":
    main()
