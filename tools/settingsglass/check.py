# SPDX-License-Identifier: GPL-2.0-only
# Look checks of tools/settingsglass: `sources <tree>`, or `pictures <dark page 24> <800x600 page 24> <150 % page 1>`.
import pathlib
import sys

from PIL import Image

PLATE_SPOT = (900, 175)     # inside the first plate of page 24, right of its words
BARE_SPOT = (1170, 175)     # the padding of the pane beside that plate
MIN_LIFT = 4                # a plate is at least this much brighter than the bare pane


def old_drawing(tree):
    rules = [
        ("kernel/user/settings/setbuild.fi", "fn search_bar", "the centred search row is back"),
        ("kernel/user/settings/setbuild.fi", "plate_node", "the side column paints its own plate"),
        ("kernel/user/settings/setsubrow.fi", "uisurface", "a link row paints a card of its own"),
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


def main():
    if sys.argv[1] == "sources":
        found = old_drawing(pathlib.Path(sys.argv[2]))
    else:
        found = pictures(*sys.argv[2:5])
    for why in found:
        print("  " + why)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
