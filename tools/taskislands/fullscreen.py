#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges the pictures of fullscreen.sh: fullscreen.py f11|video <machine dir>
import os
import sys

from PIL import Image

sys.path.append(os.path.dirname(os.path.abspath(__file__)))  # `python3 -I` leaves the script's folder out

from check import islands  # noqa: E402

TOLERANCE = 4
BESIDE = 60        # rows above an island where the fullscreen window shows its own colour
BELOW_POINTER = 330  # the pointer is parked above this row
CLOCK = (1197, 745)  # where fullscreen.sh clicks: the clock of the status island
NEAR = 24            # half the box around that click in which the terminal marks the clicked cell
TYPED = (70, 53, 300, 69)  # the terminal's prompt line, right of the blinking cursor

failures = 0


def report(ok, text):
    global failures
    failures += 0 if ok else 1
    print("  %s  %s" % ("OK  " if ok else "FAIL", text))


def close(a, b):
    return all(abs(p - q) <= TOLERANCE for p, q in zip(a, b))


def plain(img, box, colour):
    x0, y0, x1, y1 = box
    return all(low >= c - TOLERANCE and high <= c + TOLERANCE
               for (low, high), c in zip(img.crop((x0, y0, x1, y1)).getextrema(), colour))


def covered(img, dock, status, picture):
    for name, (x, y, w, h) in (("app", dock), ("status", status)):
        colour = img.getpixel((x + w // 2, y - BESIDE))
        report(plain(img, (x, y, x + w, y + h), colour), "%s: the %s island is covered" % (picture, name))


def shown(img, dock, status, picture):
    for name, (x, y, w, h) in (("app", dock), ("status", status)):
        report(not plain(img, (x, y, x + w, y + h), img.getpixel((x + w // 2, y - BESIDE))),
               "%s: the %s island is there" % (picture, name))


def same(a, b, box):
    return a.crop(box).tobytes() == b.crop(box).tobytes()


def reached(before, after, rest):
    """The click changed the picture where it landed (the terminal marks the cell) and nowhere else in `rest`."""
    x, y = CLOCK
    spot = (x - NEAR, y - NEAR, x + NEAR, y + NEAR)
    masked = after.copy()
    masked.paste(before.crop(spot), spot)
    return not same(before, after, spot) and same(before, masked, rest)


def f11(shot, dock, status, serial):
    before, full, clicked, menu, closed, typed, back, calendar = map(
        shot, ("before", "full", "clicked", "menu", "closed", "typed", "back", "calendar"))
    width, height = full.size
    rest = (0, BELOW_POINTER, width, height)
    shown(before, dock, status, "before")
    covered(full, dock, status, "fullscreen")
    report(reached(full, clicked, rest), "a click where the clock was reaches the fullscreen window and opens nothing")
    report("launcher: geom" in serial and not same(clicked, menu, rest), "the Windows key opens the start menu above it")
    report(same(clicked, closed, rest), "esc closes the start menu without a trace")
    report(not same(closed, typed, TYPED), "the keyboard is back in the fullscreen window")
    shown(back, dock, status, "after fullscreen")
    report(serial.count("calpop: open") == 1 and not same(back, calendar, rest), "the clock opens its calendar again")


def video(shot, dock, status, serial):
    full, back = shot("full"), shot("back")
    covered(full, dock, status, "video fullscreen")
    shown(back, dock, status, "after the video")


def main():
    mode, folder = sys.argv[1], sys.argv[2]
    serial = open(folder + "/serial.txt", errors="replace").read()
    dock, status = islands(serial)
    if not dock or not status:
        report(False, "both islands were published")
        sys.exit(1)

    def shot(name):
        return Image.open("%s/%s.ppm" % (folder, name)).convert("RGB")

    {"f11": f11, "video": video}[mode](shot, dock, status, serial)
    sys.exit(1 if failures else 0)


main()
