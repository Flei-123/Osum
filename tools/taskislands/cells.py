# SPDX-License-Identifier: GPL-2.0-only
"""Judges the docked button cells of a left-aligned bar (maximized.sh): cells.py <folder> <percent> <edge>."""
import re
import sys

# The bar of the gate is 48 pt thick; the approved design shows 32 pt symbols in it.
BAR_PT = 48
ICON_PT = 32
SIDE_PX = 104

failures = 0


def report(ok, text):
    global failures
    failures += 0 if ok else 1
    print("  %s  %s" % ("OK  " if ok else "FAIL", text))


def last(pattern, serial):
    found = re.findall(pattern, serial)
    if not found:
        return None
    # findall gives a plain string for a pattern with a single group.
    groups = found[-1] if isinstance(found[-1], tuple) else (found[-1],)
    return tuple(map(int, groups))


def cell(serial, name):
    return last(r"taskbar: %s x=(\d+) y=(\d+) w=(\d+) h=(\d+)" % name, serial)


def main():
    folder, percent, edge = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    serial = open(folder + "/serial.txt", errors="replace").read()
    # Everything before the first click is the docked layout.
    docked = serial.split("taskbar: click x=")[0]
    design = BAR_PT * percent // 100
    icon = design * ICON_PT // BAR_PT
    # A side bar keeps its own configured width and, so far, shows no pins.
    thick = design if edge == "bottom" else SIDE_PX
    start = cell(docked, "start")
    pinned = ["explorer"] if edge == "bottom" else []
    pins = [cell(docked, "pin " + name) for name in pinned]
    window = last(r"taskbar: btn i=0 id=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", docked)
    mark = last(r"taskbar: mark n=(\d+) x=(\d+) y=(\d+)", docked)
    patterns = [r"taskbar: pin %s .* px=(\d+)" % name for name in pinned]
    patterns.append(r"taskbar: sym btn=0 app=.* gemalt=(\d+)")
    symbols = [last(pattern, docked) for pattern in patterns]
    if not start or None in pins or not window or not mark or None in symbols:
        report(False, "trace lines missing: start=%s pins=%s window=%s mark=%s symbols=%s"
               % (start, pins, window, mark, symbols))
        return
    symbols = [value for (value,) in symbols]
    print("  measured: start=%s pins=%s window=%s mark=%s symbols=%s" % (start, pins, window, mark, symbols))
    edge_px = mark[0]
    report([edge_px] + symbols == [icon] * (len(symbols) + 1), "start and app symbols are all %d px" % icon)
    along, across = (0, 1) if edge == "bottom" else (1, 0)
    cells = [start] + pins + [window]
    report(start[along] == 0, "the start cell begins at pixel 0 of the screen edge")
    report(all(c[across + 2] == thick for c in cells), "the cells cover the whole %d px of the bar" % thick)
    report(all(a[along] + a[along + 2] == b[along] for a, b in zip(cells, cells[1:])), "the cells abut")
    inset = mark[1 + along] - start[along]
    report(inset == (start[along + 2] - icon) // 2 and 0 < inset < design // 6,
           "the start symbol has the small inset of its cell (%d px)" % inset)
    air = mark[1 + across] - start[across]
    report(air == (start[across + 2] - icon) // 2, "clear space above and below the symbol (%d px)" % air)
    report("hits=start" in serial, "a click in the start corner hits start")
    report("calpop: open" in serial, "a click in the far corner opens the calendar")


main()
sys.exit(1 if failures else 0)
