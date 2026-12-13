#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Drives the Editor window through QMP: Tab, Shift+Tab, Ctrl+Tab, then screenshots. Facts go to <out>/scenes.txt.
import os
import re
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "alttab"))
from drive import Qmp, serial_text, wait_for, shot, ppm  # noqa: E402

SCREEN_W, SCREEN_H = 1280, 800
ABS_MAX = 32767


def click(q, x, y):
    ev = [{"type": "abs", "data": {"axis": "x", "value": x * ABS_MAX // SCREEN_W}},
          {"type": "abs", "data": {"axis": "y", "value": y * ABS_MAX // SCREEN_H}}]
    q.call("input-send-event", events=ev)
    time.sleep(0.3)
    for down in (True, False):
        q.call("input-send-event", events=[{"type": "btn", "data": {"down": down, "button": "left"}}])
        time.sleep(0.1)


CARET_ROWS = range(176, 196)   # line 2 of the probe file at 1280x800
CARET_COLS = range(100, 600)
ACCENT_BLUE = (0, 90, 180)


def caret_x(ppm_path):
    """Left-most column in the caret rows that is strongly blue (the 2 px accent caret)."""
    w, h, data = ppm(ppm_path)
    for x in CARET_COLS:
        hits = 0
        for y in CARET_ROWS:
            r, g, b = data[(y * w + x) * 3:(y * w + x) * 3 + 3]
            if b > 150 and r < 60 and g < 140:
                hits += 1
        if hits >= 10:
            return x
    return -1


FIELD = (70, 154, 1034, 722)   # text field box at 1280x800
CORNER_SPAN = 14


def red_corner_px(ppm_path):
    """Strongly red pixels in the four corner squares of the text field (focus-ring leftovers)."""
    w, h, data = ppm(ppm_path)
    x0, y0, x1, y1 = FIELD
    count = 0
    for cx, cy in ((x0, y0), (x1, y0), (x0, y1), (x1, y1)):
        for y in range(cy - CORNER_SPAN, cy + CORNER_SPAN):
            for x in range(cx - CORNER_SPAN, cx + CORNER_SPAN):
                r, g, b = data[(y * w + x) * 3:(y * w + x) * 3 + 3]
                if r > 150 and g < 90 and b < 90:
                    count += 1
    return count


def caret_now(mon, path):
    """The caret blinks, so sample until a frame shows it."""
    for _ in range(8):
        shot(mon, path)
        x = caret_x(path)
        if x >= 0:
            return x
        time.sleep(0.25)
    return -1


def main():
    qmp_path, mon, ser, out = sys.argv[1:5]
    q = Qmp(qmp_path)
    facts = []
    wait_for(ser, r"nedit: tab (\d+)", 0, 90)
    time.sleep(1.5)
    click(q, 500, 200)
    time.sleep(1.0)
    q.tap("home")
    time.sleep(0.5)
    x0 = caret_now(mon, out + "/focus.ppm")
    facts.append("caret_x_start=%d" % x0)
    facts.append("red_corner_px=%d" % red_corner_px(out + "/focus.ppm"))

    q.tap("tab")
    time.sleep(1.0)
    x1 = caret_now(mon, out + "/after_tab.ppm")
    facts.append("tab_caret_dx=%d" % (x1 - x0 if x0 >= 0 and x1 >= 0 else -9999))

    q.key("shift", True)
    q.tap("tab")
    q.key("shift", False)
    time.sleep(1.0)
    x2 = caret_now(mon, out + "/after_btab.ppm")
    facts.append("btab_caret_dx=%d" % (x2 - x1 if x1 >= 0 and x2 >= 0 else -9999))

    q.key("ctrl_l", True)
    q.tap("tab")
    q.key("ctrl_l", False)
    time.sleep(1.0)
    shot(mon, out + "/after_ctrltab.ppm")
    with open(out + "/scenes.txt", "w") as f:
        f.write("\n".join(facts) + "\n")


main()
