#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <audit outdir> <drive log> <label>: judge a run of tools/popups/script.txt by serial lines and screenshots."""
import re
import sys

from PIL import Image, ImageChops


def differs(out, a, b, box):
    one, two = (Image.open(f"{out}/{n}.png").convert("RGB").crop(box) for n in (a, b))
    return ImageChops.difference(one, two).getbbox() is not None


def rects(serial, pattern):
    return [tuple(int(v) for v in m) for m in re.findall(pattern, serial)]


def below_window(out, popups):
    """The lowest rows of the popup lie under the program window and are really painted there."""
    x, y, w, h = popups[0]
    return differs(out, "long-open", "app", (x, y + h - h // 8, x + w, y + h))


def focus_kept(serial):
    """No focus change between the first popup of the program and the line that closes it."""
    start = serial.find("popup: geom")
    end = serial.find("popup: closed", start)
    return start >= 0 and end > start and "wm: fokus id=" not in serial[start:end]


def picks(serial):
    return [int(v) for v in re.findall(r"popupdemo: pick=(\d+)", serial)]


def checks(out, serial, log):
    everything = serial
    # menus of desktop and task bar stand before and after the two programs
    serial = serial[serial.find("popupdemo: rect"):]
    calc_end = serial.find("popup: closed", serial.find("popup: geom", serial.find("rechner: ready")))
    after = serial[calc_end + 1:]
    serial = serial[:calc_end + 14]
    popups = rects(serial, r"popup: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
    tips = rects(serial, r"tip: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
    got = picks(serial)
    yield "every step of the script found its element or event", not re.search(r"NO RECT|NOT THERE", log)
    before = everything[:everything.find("popupdemo: rect")]
    yield "the desktop menu takes Escape", "popup: geom" in before and "popup: closed" in before
    yield "the task bar menu takes Escape", "popup: geom" in after and "popup: closed" in after
    yield "a long list opens in the popup window", bool(popups) and below_window(out, popups)
    yield "the program keeps the focus while its menu is open", focus_kept(serial)
    yield "arrows and Enter pick in the popup", got[:1] == [3]
    yield "End reaches the fortieth row", got[1:2] == [40] and differs_rows(out, popups, "long-open", "long-end")
    yield "type-ahead picks by first letter", got[2:3] == [2]
    yield "the wheel scrolls the list", got[3:4] == [6] and differs_rows(out, popups, "long-open", "long-wheel")
    yield "escape and a click beside the list close it", serial.count("popup: closed") >= 6
    yield "a menu that fits stays in the window", len(popups) == 7
    yield "a tooltip past the edge gets its own window", bool(tips) and differs(out, "tip-open", "tip-left", box(tips[0]))
    yield "leaving the control takes the tooltip away", "tip: off" in serial
    yield "closing the program leaves no tooltip", bool(tips) and not differs(out, "tip-closed", "desk", left_third(tips[-1]))
    yield "a second program opens its list outside", len(popups) >= 7 and focus_kept(serial[serial.rfind("rechner: ready"):])
    yield "the second program takes the keyboard pick", differs(out, "calc-picked", "calc-units", (0, 0, 640, 700))


def box(r):
    x, y, w, h = r
    return (x, y, x + w, y + h)


def left_third(r):
    """The part of the tooltip over plain wallpaper: its right side lies over the clock of the task bar."""
    x, y, w, h = r
    return (x, y, x + w // 3, y + h)


def differs_rows(out, popups, a, b):
    return bool(popups) and differs(out, a, b, box(popups[0]))


def main():
    out, log_path, label = sys.argv[1:4]
    serial = open(f"{out}/serial.txt", errors="replace").read()
    log = open(log_path, errors="replace").read()
    results = []
    try:
        for name, ok in checks(out, serial, log):
            results.append((name, ok))
    except (OSError, IndexError) as error:
        results.append((f"evidence missing: {error}", False))
    for name, ok in results:
        print(f"{'PASS' if ok else 'FAIL'}  {label}: {name}")


if __name__ == "__main__":
    main()
