# SPDX-License-Identifier: GPL-2.0-only
# Look checks of tools/settingsglass: `sources <tree>`, `pictures <dark page 24> <800x600 page 24> <150 % page 1>`, or
# `shape <German page 24 at 125 %>`, or `radius <page 0 without a radius line> <radius 8> <radius 20>`.
import pathlib
import sys

from PIL import Image, ImageChops

PLATE_SPOT = (900, 175)     # inside the first plate of page 24, right of its words
BARE_SPOT = (1170, 175)     # the padding of the pane beside that plate
MIN_LIFT = 4                # a plate is at least this much brighter than the bare pane
FIRST_LETTER = (495, 218, 525, 236)   # the "H" that starts the first caption, in a column that clips
INK = 90                    # brightness from which a pixel belongs to a letter
STEM_ROWS = 8               # ink rows that make a column a stem of that letter
UNDER_HEADER = 58           # last rows of the header
EDGE_X, INNER_X = 2, 30     # beside the window's left edge and well away from it


def old_drawing(tree):
    rules = [
        ("kernel/user/settings/setbuild.fi", "fn search_bar", "the centred search row is back"),
        ("kernel/user/settings/setbuild.fi", "plate_node", "the side column paints its own plate"),
        ("kernel/user/settings/setsyscat.fi", "two_cols", "pages have two card columns again"),
    ]
    found = [why for path, word, why in rules if word in (tree / path).read_text()]
    if "setframe.use()" not in (tree / "kernel/user/settings.fi").read_text():
        found.append("the window is no glass page")
    return found


def brightness(picture, spot):
    return sum(picture.getpixel(spot)) / 3


def pictures(page, low, scaled):
    found = []
    shot = Image.open(page).convert("RGB")
    lift = brightness(shot, PLATE_SPOT) - brightness(shot, BARE_SPOT)
    if lift < MIN_LIFT:
        found.append("no plate behind the rows (lift %.1f)" % lift)
    # 1920x1080 at 150 % and 800x600 both leave less than the screen: the taskbar needs its room.
    for path, limit in ((low, (800, 600 - 48)), (scaled, (1920, 1080 - 72))):
        size = Image.open(path).size
        if size[0] > limit[0] or size[1] > limit[1]:
            found.append("window %dx%d does not fit %dx%d" % (size + limit))
    return found


def stem_ends(picture):
    crop = picture.crop(FIRST_LETTER).convert("L")
    columns = ([y for y in range(crop.height) if crop.getpixel((x, y)) > INK] for x in range(crop.width))
    return [rows[-1] for rows in columns if len(rows) >= STEM_ROWS]


def shape(page):
    found = []
    shot = Image.open(page).convert("RGB")
    ends = stem_ends(shot)
    if len(ends) < 2 or max(ends) != min(ends):
        found.append("the first letter of a caption is cut (stems end in rows %s)" % ends)
    edge, inner = shot.getpixel((EDGE_X, UNDER_HEADER)), shot.getpixel((INNER_X, UNDER_HEADER))
    if max(abs(a - b) for a, b in zip(edge, inner)) > 1:
        found.append("the header has a round lower corner (%s at the edge, %s inside)" % (edge, inner))
    return found


def same(first, second):
    return ImageChops.difference(Image.open(first).convert("RGB"), Image.open(second).convert("RGB")).getbbox() is None


def radius(untouched, design, wide):
    found = []
    if not same(untouched, design):
        found.append("the radius a device has by default changes the look")
    if same(design, wide):
        found.append("the corner radius of the theme changes nothing")
    return found


def main():
    if sys.argv[1] == "sources":
        found = old_drawing(pathlib.Path(sys.argv[2]))
    elif sys.argv[1] == "radius":
        found = radius(*sys.argv[2:5])
    elif sys.argv[1] == "shape":
        found = shape(sys.argv[2])
    else:
        found = pictures(*sys.argv[2:5])
    for why in found:
        print("  " + why)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
