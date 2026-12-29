#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges the pictures of one boot.sh run of scene.txt + switch.txt: a foreign stylesheet repaints every surface while the
# programs run, a broken one leaves the built-in look. Points are bare pane or bar pixels of the 1280x800 scene.
import sys

POINTS = {
    "bar": ("02-control", "12-foreign-control", (1140, 735)),
    "control centre": ("02-control", "12-foreign-control", (1240, 520)),
    "start menu": ("03-start", "13-foreign-start", (20, 500)),
}
SETTINGS = ("14-foreign-settings", (590, 130))
CHANGED = 24  # how much redder than before: the foreign sheet is crimson, the backdrop stays the same


def pixel(folder, name, xy):
    with open("%s/%s.ppm" % (folder, name), "rb") as f:
        assert f.readline() == b"P6\n"
        width = int(f.readline().split()[0])
        f.readline()
        data = f.read()
    at = (xy[1] * width + xy[0]) * 3
    return tuple(data[at:at + 3])


def redness(c):
    return c[0] - c[2]


def apart(a, b):
    return sum(abs(x - y) for x, y in zip(a, b))


def main(folder):
    for what, (before, after, xy) in POINTS.items():
        a, b = pixel(folder, before, xy), pixel(folder, after, xy)
        print("%s %s takes the foreign sheet %s -> %s" % ("OK" if redness(b) - redness(a) >= CHANGED else "FAIL", what, a, b))
    name, xy = SETTINGS
    r, g, b = pixel(folder, name, xy)
    print("%s settings stand on the foreign pane (%d, %d, %d)" % ("OK" if r > b else "FAIL", r, g, b))
    a, b = pixel(folder, "00-bar", (1240, 735)), pixel(folder, "22-broken-control", (1240, 735))
    print("%s the broken sheet is refused: built-in bar %s / %s" % ("OK" if apart(a, b) < CHANGED else "FAIL", a, b))
    # where the menu window stands before it is moved
    a, b = pixel(folder, "00-bar", (150, 120)), pixel(folder, "06-menu", (150, 120))
    print("%s no second menu in the corner of the screen %s / %s" % ("OK" if apart(a, b) < CHANGED else "FAIL", a, b))


main(sys.argv[1])
