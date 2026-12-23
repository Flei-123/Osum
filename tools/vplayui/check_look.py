#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check_look.py <outdir> <label>: the controls of the player lie side by side inside the window."""
import re
import sys

CONTROLS = ("play", "back", "fwd", "mute", "volume", "speed", "mini", "full", "open")

out, label = sys.argv[1], sys.argv[2]
with open(out + "/serial.txt", "rb") as handle:
    serial = handle.read().decode("latin1")


def check(name, good):
    print("  %s  %s: %s" % ("OK  " if good else "FAIL", label, name))


def last_rects(text):
    rects = {}
    pattern = r"vplay: rect name=(\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)"
    for name, *numbers in re.findall(pattern, text):
        rects[name] = tuple(int(n) for n in numbers)
    return rects


def overlap(a, b):
    return (a[0] < b[0] + b[2] and b[0] < a[0] + a[2]
            and a[1] < b[1] + b[3] and b[1] < a[1] + a[3])


player = serial.split("vplay: view mini")[0]
rects = last_rects(player)
missing = [n for n in CONTROLS if n not in rects]
check("all controls are drawn (missing: %s)" % ",".join(missing), not missing)
shown = [rects[n] for n in CONTROLS if n in rects]
check("no control is squeezed away", all(r[2] >= 24 and r[3] >= 16 for r in shown))
width = rects.get("image", (0, 0, 0, 0))
check("controls stay inside the window width", all(r[0] + r[2] <= width[0] * 2 + width[2] for r in shown))
pairs = [(i, j) for i in range(len(shown)) for j in range(i + 1, len(shown)) if overlap(shown[i], shown[j])]
check("controls do not overlap", not pairs)
check("mini window opens", "vplay: view mini" in serial)
