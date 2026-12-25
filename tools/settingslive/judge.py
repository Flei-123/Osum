#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges the pictures of one boot (--effects: the boot of effects.txt).
# With --expect-red (counter-proof) every check of a change must FAIL.
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "darksync"))
from check import median_luma, read_ppm  # noqa: E402

LIGHT_MIN = 180
DARK_MAX = 90
# 1280x800, the Settings window covers x 20..1020: these areas are only ever taskbar, title bar or desktop.
TASKBAR = (0, 760, 1280, 40)
TITLE_BAR = (200, 10, 500, 20)
FREE_DESKTOP = (1040, 250, 230, 450)
ICON_LAYER = (0, 0, 600, 700)
ICON_CELLS = (8, 8, 80, 200)
COVERED_MIN = 0.90
ICONS_MIN = 0.05
SIGNED_IN = "glogin: uid=1000"
# The strip just right of the Settings window: empty desktop unless a window shadow falls on it.
SHADOW_STRIP = (1023, 300, 5, 300)
SHADOWED_MAX = 210


def red_share(picture, rect):
    width, _, px = picture
    x0, y0, w, h = rect
    red = 0
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            o = (y * width + x) * 3
            red += px[o] > 150 and px[o + 1] < 60 and px[o + 2] < 60
    return red / (w * h)


# (kind, picture, name, measure, rect, passes): "change" checks are what the counter-proof must turn red.
CHECKS = [
    ("setup", "01-light", "taskbar is light", median_luma, TASKBAR, lambda v: v > LIGHT_MIN),
    ("setup", "01-light", "title bar is light", median_luma, TITLE_BAR, lambda v: v > LIGHT_MIN),
    ("setup", "01-light", "desktop is light", median_luma, FREE_DESKTOP, lambda v: v > LIGHT_MIN),
    ("change", "02-dark", "taskbar is dark", median_luma, TASKBAR, lambda v: v < DARK_MAX),
    ("change", "02-dark", "title bar is dark", median_luma, TITLE_BAR, lambda v: v < DARK_MAX),
    ("change", "02-dark", "desktop is dark", median_luma, FREE_DESKTOP, lambda v: v < DARK_MAX),
    ("change", "05-red", "desktop shows the new picture", red_share, FREE_DESKTOP, lambda v: v > COVERED_MIN),
    ("guard", "05-secret", "an unreadable picture is refused", red_share, FREE_DESKTOP, lambda v: v > COVERED_MIN),
    ("change", "06-icons", "icon layer shows the new picture", red_share, ICON_LAYER, lambda v: v > COVERED_MIN),
    ("setup", "06-icons", "icons are still painted", lambda p, r: 1 - red_share(p, r), ICON_CELLS,
     lambda v: v > ICONS_MIN),
]
EFFECT_CHECKS = [
    ("setup", "10-effects", "no shadow beside the window yet", median_luma, SHADOW_STRIP, lambda v: v > LIGHT_MIN),
    ("change", "11-shadow", "a shadow is drawn beside the window", median_luma, SHADOW_STRIP,
     lambda v: v < SHADOWED_MAX),
]


def judge(run, checks, expect_red):
    log = open(os.path.join(run, "serial.txt"), errors="replace").read()
    bad = 0
    if SIGNED_IN not in log:
        print("FAIL the session is not the ordinary account (%s missing)" % SIGNED_IN)
        return 1
    for kind, name, what, measure, rect, passes in checks:
        # These depend on the changed picture, so they say nothing in the counter-proof.
        if expect_red and (kind == "guard" or (name == "06-icons" and kind == "setup")):
            continue
        path = os.path.join(run, name + ".ppm")
        if not os.path.exists(path):
            print("FAIL %s: picture %s is missing" % (what, name))
            bad += 1
            continue
        value = measure(read_ppm(path), rect)
        wanted = not (expect_red and kind == "change")
        good = passes(value) == wanted
        bad += not good
        label = what if wanted else "counter-proof, NOT " + what
        print("%s %s (%s: %.2f)" % ("OK  " if good else "FAIL", label, name, value))
    return 1 if bad else 0


if __name__ == "__main__":
    flags = sys.argv[2:]
    sys.exit(judge(sys.argv[1], EFFECT_CHECKS if "--effects" in flags else CHECKS, "--expect-red" in flags))
