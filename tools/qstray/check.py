#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judge the `qs:` report lines and pictures of tools/qstray/run.sh: <serial> <scale> <main.ppm>"""
import re
import sys

# The visits of the script in order: what was clicked, and the pages the panel showed until it closed.
VISITS = [("left click on network", ["main"]), ("left click on sound", ["main"]), ("left click on battery", ["main"]),
          ("right click on battery", ["power"]), ("battery click, battery button, right clicks", ["main", "power", "net", "sound"])]
# Points from the left of the battery button: the symbol box is 44 wide, the words start at 54.
GAP_FROM, GAP_TO = 45, 52


def page_of(block):
    if "qs: batbtn" in block:
        return "main"
    if "qs: pwmore" in block:
        return "power"
    if "qsnet: box" in block:
        return "net"
    if "qs: slider vol" in block or "qs: vol" in block:
        return "sound"
    return None


def visits(serial):
    """Per opening the pages in the order they were reported, repeats folded."""
    found = []
    for part in serial.split("qs: open ")[1:]:
        part = part.split("qs: closed by ")[0]
        pages = []
        for block in re.split(r"(?=qs: batbtn|qs: pwback|qsnet: box)", part)[1:]:
            page = page_of(block)
            if page and pages[-1:] != [page]:
                pages.append(page)
        found.append(pages)
    return found


def controls(serial, visit):
    """The boxes of the energy page reported during one opening. Boxes, not pixels: a row keeps its hover after the pointer left."""
    parts = serial.split("qs: open ")[1:]
    if visit >= len(parts):
        return set()
    return set(re.findall(r"qs: (?:pwback|pwrow|saver|pwmore).*", parts[visit].split("qs: closed by ")[0]))


def load(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], data[at + 1:]


def box(line):
    return [int(v) for v in re.search(r"x=(\d+) y=(\d+) w=(\d+) h=(\d+)", line).groups()]


def crop(picture, x, y, w, h):
    width, pixels = picture
    return [pixels[3 * (row * width + x):3 * (row * width + x + w)] for row in range(y, y + h)]


def uneven_rows(rows, limit=24):
    """Rows of a strip that hold ink: their pixels differ visibly among themselves."""
    return sum(any(max(row[c::3]) - min(row[c::3]) > limit for c in range(3)) for row in rows)


def say(good, text):
    print(("OK " if good else "FAIL ") + text)


def main():
    serial = open(sys.argv[1], errors="replace").read()
    scale = int(sys.argv[2])
    main_shot = load(sys.argv[3])
    seen = visits(serial)
    for index, (what, want) in enumerate(VISITS):
        got = seen[index] if index < len(seen) else None
        say(got == want, "%s shows %s (got %s)" % (what, ", ".join(want), got))
    say("qs: closed by outside" not in serial, "no tray click closed the panel as a click beside it")
    say("context tray" not in serial, "no right click opened a menu instead")

    opened = [box(l) for l in re.findall(r"qs: open .*", serial)]
    line = re.search(r"qs: batline \[(.*)\]", serial)
    words = line.group(1) if line else None
    say(bool(words) and "%" not in words, "the battery line carries no percentage of its own: %r" % words)
    mark = re.search(r"qs: batbtn .*", serial)
    if not opened or not mark:
        say(False, "no box of the panel or the battery button")
        return
    px, py = opened[0][:2]
    x, y, _, h = box(mark.group(0))
    gap = crop(main_shot, px + x + GAP_FROM * scale, py + y, (GAP_TO - GAP_FROM) * scale, h)
    say(uneven_rows(gap) == 0, "clear gap between the battery symbol and the words (%d rows with ink)" % uneven_rows(gap))
    ink = crop(main_shot, px + x, py + y, GAP_FROM * scale, h)
    say(uneven_rows(ink) > 0, "the battery symbol is drawn")

    right, button = controls(serial, 3), controls(serial, 4)
    say(bool(right) and right == button, "right click and battery button build the same controls (%d and %d)" % (len(right), len(button)))


main()
