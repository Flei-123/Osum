#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Waits that end on a guest event instead of a fixed time (see README.md, used by drive.py)."""
import os
import time

POLL = 0.2
# WHY: under load the guest can take a moment to react at all, so "nothing moved" counts only after this long
FLOOR = 0.8
QUIET = 0.6
# WHY: a settled screen still changes a little (caret, clock, the counters of the diagnostic board); a redraw is far larger
REDRAW_PIXELS = 1500
# the kernel prints these on a timer, whatever the programs do
HEARTBEAT = (b"tafel:", b"r3:", b"wpe:", b"wm: schlieren")


def ppm_complete(path):
    """A screendump is finished once the file holds every pixel its header promises."""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as f:
            head = f.read(64).split(b"\n", 3)
        if len(head) < 4:
            return False
        width, height = (int(v) for v in head[1].split())
    except (OSError, ValueError):
        return False
    return head[0] == b"P6" and size == sum(len(line) + 1 for line in head[:3]) + width * height * 3


def redrawn(before, after):
    """True when more changed between two screendumps than the small things that always move."""
    if before == after:
        return False
    head = before.split(b"\n", 3)
    if len(before) != len(after) or len(head) < 4:
        return True
    stride = int(head[1].split()[0]) * 3
    changed = 0
    for row in range(len(before) - len(head[3]), len(before), stride):
        a, b = before[row:row + stride], after[row:row + stride]
        if a == b:
            continue
        diff = (int.from_bytes(a, "big") ^ int.from_bytes(b, "big")).to_bytes(len(a), "big")
        changed += len(diff) - diff.count(0)
        if changed > REDRAW_PIXELS * 3:
            return True
    return False


def activity(serial):
    """How many serial lines something other than the heartbeat wrote."""
    try:
        with open(serial, "rb") as f:
            return sum(1 for line in f if not line.startswith(HEARTBEAT))
    except OSError:
        return 0


def wait_quiet(frame, serial, cap):
    """Returns once screen and serial line stood still, at the latest after cap seconds.  frame() gives PPM bytes or None."""
    start = time.time()
    previous, length, still_since = None, -1, start
    while time.time() - start < cap:
        now, size = frame(), activity(serial)
        if now is None or previous is None or size != length or redrawn(previous, now):
            still_since = time.time()
        previous, length = now, size
        if time.time() - start >= FLOOR and time.time() - still_since >= QUIET:
            break
        time.sleep(max(0.0, min(POLL, cap - (time.time() - start))))
    return time.time() - start
