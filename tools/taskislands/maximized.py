#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges the pictures of maximized.sh: maximized.py dock|close|hide|float|live <machine dir>
import re
import sys

from PIL import Image

WIDTH, HEIGHT = 1280, 800
THICK = 48
DOCK_TOP = HEIGHT - THICK
PANE = "taskbar: island %d x=%d y=%d w=%d h=%d r=%d"
TOLERANCE = 4
FRAME_CHROMA = 20            # the dark window and its hairline are grey; bar tint and wallpaper are not
STRIPE_RANGE = 80           # bare striped wallpaper swings at least this much, glass and windows far less
EDGE_X = 5                  # a column inside every maximised window, left of every island
CORNER = (4, 778, 60, 798)  # bare wallpaper here while the bar floats: left of the islands, under the window

failures = 0


def report(ok, text):
    global failures
    failures += 0 if ok else 1
    print("  %s  %s" % ("OK  " if ok else "FAIL", text))


def striped(img, box=CORNER):
    low, high = img.crop(box).getextrema()[0]
    return high - low >= STRIPE_RANGE


def window_bottom(img):
    """First row below the middle where the column is no longer the grey of the maximised window and its frame."""
    for y in range(HEIGHT // 2, HEIGHT):
        pixel = img.getpixel((EDGE_X, y))
        if max(pixel) - min(pixel) > FRAME_CHROMA:
            return y
    return HEIGHT


def band(serial):
    sizes = re.findall(r"taskbar: strut edge=0 size=(\d+)", serial)
    return int(sizes[0]) if sizes else 0


def floating(img, what):
    report(striped(img), "%s: the islands float, wallpaper beside them" % what)


def dock(shot, serial):
    floating(shot("floating"), "desktop")
    docked = shot("docked")
    report(PANE % (0, 0, DOCK_TOP, WIDTH, THICK, 0) in serial, "maximised: one square bar of %d px over the width" % THICK)
    report(window_bottom(docked) == DOCK_TOP, "maximised: the window ends on the bar (row %d)" % window_bottom(docked))
    report(not striped(docked), "maximised: no wallpaper strip")
    report("calpop: open" in serial, "maximised: the clock in the bar opens the calendar")
    floating(shot("restored"), "restored")
    floating(shot("minimised"), "minimised")
    frames = [int(n) for n in re.findall(r"taskbar: shape dock=\d+ frames=(\d+)", serial)]
    report(len(frames) >= 4 and max(frames) > 1, "the shape changes are a motion (frames %s)" % frames)


def close(shot, serial):
    floating(shot("closed"), "window closed")


def hide(shot, serial):
    hidden, clicked, revealed, left = map(shot, ("hidden", "clicked", "revealed", "left"))
    report(window_bottom(hidden) == HEIGHT, "maximised: the window has the whole height")
    report("calpop: open" not in serial and clicked.crop((1173, 751, 1221, 799)).tobytes()
           != hidden.crop((1173, 751, 1221, 799)).tobytes(), "a click where the clock was reaches the window")
    mid = (300, 770)
    report(revealed.crop((0, 700, WIDTH, HEIGHT)).tobytes() != left.crop((0, 700, WIDTH, HEIGHT)).tobytes(),
           "the pointer at the edge shows the islands")
    report(revealed.getpixel(mid) == left.getpixel(mid) and not striped(revealed),
           "the revealed islands lie above the window, which keeps its size")
    report(serial.count("wm: work x=") <= serial.split("taskbar: hide")[0].count("wm: work x="),
           "hiding and showing never changes the work area")
    floating(shot("restored"), "restored")


def floats(shot, serial):
    img = shot("maximised")
    report(window_bottom(img) == HEIGHT - band(serial), "maximised: the window ends above the band (row %d, band %d)"
           % (window_bottom(img), band(serial)))
    report("taskbar: shape dock=1000" not in serial, "maximised: the bar keeps floating")


def live(shot, serial):
    docked, switched, greyed = map(shot, ("docked", "switched", "greyed"))
    report(not striped(docked), "docked before the switch")
    floating(switched, "after choosing \"keep floating\"")
    report("wrote=1" in serial and "maximized=float" in serial, "Settings wrote maximized=float to the conf")
    # The page may scroll between the two pictures, so each one is cut at the rect reported for it.
    before = chooser_box(serial.split("wrote=2")[0])
    after = chooser_box(serial)
    changed = bool(before and after) and switched.crop(before).tobytes() != greyed.crop(after).tobytes()
    report(changed, "auto-hide greys the choice")


def chooser_box(serial):
    rects = re.findall(r"settings: rect name=tbmax x=\d+ y=\d+ w=(\d+) h=(\d+) ax=(\d+) ay=(\d+)", serial)
    if not rects:
        return None
    w, h, x, y = map(int, rects[-1])
    return (x, y, x + w, y + h)


def main():
    mode, folder = sys.argv[1], sys.argv[2]
    serial = open(folder + "/serial.txt", errors="replace").read()

    def shot(name):
        return Image.open("%s/%s.ppm" % (folder, name)).convert("RGB")

    try:
        {"dock": dock, "close": close, "hide": hide, "float": floats, "live": live}[mode](shot, serial)
    except FileNotFoundError as missing:
        report(False, "picture %s is missing" % missing.filename)
    sys.exit(1 if failures else 0)


main()
