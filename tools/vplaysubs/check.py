#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <outdir> <walk|label>: serial lines and screenshots of tools/vplaysubs/*.txt."""
import os
import re
import sys

import numpy as np

# Pixels that have to differ before two screenshots count as showing something else.
CHANGED_PX = 400

out, label = sys.argv[1], sys.argv[2]
with open(os.path.join(out, "serial.txt"), "rb") as handle:
    serial = handle.read().decode("latin1")


def check(name, good):
    print("  %s  %s: %s" % ("OK  " if good else "FAIL", label, name))


def after(marker, pattern):
    start = serial.find(marker)
    return start >= 0 and re.search(pattern, serial[start:]) is not None


def photo(name):
    with open(os.path.join(out, name + ".ppm"), "rb") as handle:
        data = handle.read()
    head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
    width, height = int(head.group(1)), int(head.group(2))
    return np.frombuffer(data[head.end():], dtype=np.uint8).reshape(height, width, 3).astype(np.int16)


def differs(a, b):
    try:
        return int((photo(a) != photo(b)).any(axis=2).sum()) > CHANGED_PX
    except (OSError, AttributeError, ValueError):
        return False


def preview_ok():
    shown = re.findall(r"vplay: preview ms=(\d+) key=(\d+) sum=(\d+)", serial)
    return any(int(key) <= int(ms) and int(total) > 0 for ms, key, total in shown)


check("the file next to the film is shown on its own", "vplay: cue External one|second line" in serial)
check("the seek bar previews a key frame", preview_ok())
check("no program fault", re.search(r"user fault|PANIC|kernel panic", serial) is None)

if label == "walk":
    check("the popup picks the English sound", after("vplay: cue External", r"vplay: audio track=1"))
    check("B switches back to the first sound", after("vplay: audio track=1", r"vplay: audio track=0"))
    check("V switches the subtitle off", after("vplay: audio track=0", r"vplay: cue \r?\n"))
    check("V reaches the track inside the film", after("vplay: audio track=0", r"vplay: cue Embedded one"))
    check("switched off means no line on the picture", differs("01-external", "03-off"))
    check("the embedded line is drawn", differs("03-off", "04-embedded"))
    check("the popup is drawn", differs("01-external", "02-menu"))
    check("the preview is drawn", differs("04-embedded", "05-preview"))
    check("the preview goes away with the pointer", differs("05-preview", "06-no-preview"))
    check("a broken subtitle file is refused", "vplay: subs unreadable" in serial)
    check("playback goes on after it", after("vplay: subs unreadable", r"vplay: state playing"))
