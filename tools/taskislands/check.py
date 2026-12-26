#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Judges one screenshot of the floating task bar over a two-colour striped wallpaper.
# usage: check.py <screen.ppm> <serial.txt> [gap-only]
import re
import sys

from PIL import Image

STRIPE_A = (200, 40, 40)
STRIPE_B = (40, 40, 200)
TOLERANCE = 8
MARGIN = 20  # the dock gap token at 100 %
SHADOW_REACH = 32  # keep the gap samples clear of the island shadows

failures = 0


def report(ok, text):
    global failures
    failures += 0 if ok else 1
    print("  %s  %s" % ("OK  " if ok else "FAIL", text))


def islands(serial):
    found = {}
    for m in re.finditer(r"taskbar: island (\d) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", serial):
        found[int(m.group(1))] = tuple(int(v) for v in m.groups()[1:])
    return found.get(0), found.get(1)


def is_wallpaper(pixel):
    return any(all(abs(p - c) <= TOLERANCE for p, c in zip(pixel, stripe)) for stripe in (STRIPE_A, STRIPE_B))


def plain_share(img, x0, x1, y):
    hits = sum(is_wallpaper(img.getpixel((x, y))) for x in range(x0, x1))
    return hits / max(1, x1 - x0)


def check_gap(img, dock, status):
    x0 = dock[0] + dock[2] + SHADOW_REACH
    x1 = status[0] - SHADOW_REACH
    share = plain_share(img, x0, x1, dock[1] + dock[3] // 2)
    report(x1 - x0 > 16 and share == 1.0, "wallpaper is untouched between the islands (%d..%d: %.2f)" % (x0, x1, share))


def check_place(img, dock, status):
    width, height = img.size
    centre = dock[0] + dock[2] // 2
    report(abs(centre - width // 2) <= 2, "the app island is centred (centre %d of %d)" % (centre, width))
    right = status[0] + status[2]
    report(right == width - MARGIN, "the status island hangs %d px off the right edge (ends %d)" % (MARGIN, right))
    bottoms = (dock[1] + dock[3], status[1] + status[3])
    report(bottoms == (height - MARGIN,) * 2, "both islands float %d px above the bottom (%s)" % (MARGIN, bottoms))


def check_glass(img, name, box):
    x, y, w, h = box
    share = plain_share(img, x + h // 3, x + w - h // 3, y + 3)
    report(share == 0.0, "the %s island is glass, not bare wallpaper (%.2f)" % (name, share))


def check_calendar(serial, status):
    m = re.search(r"calpop: open .*?y=(\d+) w=\d+ h=(\d+)", serial)
    if not m:
        report(False, "the calendar opened from the status island")
        return
    bottom = int(m.group(1)) + int(m.group(2))
    report(bottom <= status[1], "the calendar ends above the status island (%d <= %d)" % (bottom, status[1]))


def check_clicks(serial):
    desk = serial.count("desktop: context open")
    report(desk == 1, "a right click in the gap reaches the desktop, one on the island does not (%d)" % desk)
    report("taskbar: context" in serial, "a right click on the island reaches the task bar")


def main():
    img = Image.open(sys.argv[1]).convert("RGB")
    with open(sys.argv[2], "rb") as handle:
        serial = handle.read().decode("latin-1")
    dock, status = islands(serial)
    if not dock or not status:
        report(False, "both islands were published")
        return 1
    check_gap(img, dock, status)
    if "gap-only" not in sys.argv[3:]:
        check_place(img, dock, status)
        check_glass(img, "app", dock)
        check_glass(img, "status", status)
        check_calendar(serial, status)
        check_clicks(serial)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
