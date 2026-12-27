"""Did the list rows finish their entrance animation without any input? (tools/storelist/click.sh)

usage: rowsettled.py <scale> <rect dump> <window trace> <screenshot>
A row that is still fading in has its card only under the icon. The lower card edge therefore has to look the same
under the action button (right end) as under the icon (left end). Prints one OK/FAIL line.
"""
import sys

from PIL import Image

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import check  # noqa: E402
import clickpoint  # noqa: E402

ICON_X = 28  # dp from the left edge of the row
EDGE_SPAN = 5  # dp above and below the card edge: border and shadow
TOLERANCE = 6  # per colour channel


def edge_profile(image, x, y, span):
    return [image.getpixel((x, y + d)) for d in range(-span, span + 1)]


def same(a, b):
    return all(abs(p - q) <= TOLERANCE for u, v in zip(a, b) for p, q in zip(u, v))


def main():
    scale, rect_path, trace_path, shot_path = sys.argv[1:5]
    scale = float(scale)
    origin = clickpoint.window_origin(trace_path)
    tiles = clickpoint.row_tiles(check.last_group(rect_path, scale))
    if not origin or not tiles:
        print("FAIL no list row to measure")
        return
    image = Image.open(shot_path).convert("RGB")
    first = tiles[0]
    action_x = first[2] + first[4] + check.ACTION_GAP + check.ACTION_W / 2
    y = round(origin[1] + (first[3] + first[5]) * scale)
    left, right = (edge_profile(image, round(origin[0] + x * scale), y, round(EDGE_SPAN * scale)) for x in (first[2] + ICON_X, action_x))
    visible = not same(left, [left[-1]] * len(left))
    ok = visible and same(left, right)
    print(("OK" if ok else "FAIL") + " the first row is drawn completely before any input arrives")


main()
