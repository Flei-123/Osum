#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reads the serial log of a burst-resize run and checks the drag-resize coalescing (kernel/ui/wm/wmresize.fi).

usage: check.py <serial.txt>   exit 0 = all checks pass
"""
import re
import sys

ser = open(sys.argv[1], errors="replace").read()
failed = 0


def ok(cond, text):
    global failed
    print(("  OK    " if cond else "  FAIL  ") + text)
    if not cond:
        failed += 1


GEZOGEN = re.compile(r"wm: gezogen id=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)(?: req=(\d+) app=(\d+) unl=(\d+))?")
drags = GEZOGEN.findall(ser)
wid = drags[0][0] if drags else "0"
start = re.search(r"wm: fen i=\d+ id=%s x=(\d+) y=(\d+) w=(\d+) h=(\d+)" % wid, ser)

ok(start is not None, "window %s geometry reported before the first drag" % wid)
ok(len(drags) == 4, "four drags reported (%d)" % len(drags))
per_move = len(re.findall(r"^wm: zieh k=", ser, re.M))
ok(per_move == 0, "no per-move serial line from the resize drag (%d found)" % per_move)

if start and len(drags) == 4:
    w0, h0 = int(start.group(3)), int(start.group(4))
    w = [int(d[3]) for d in drags]
    h = [int(d[4]) for d in drags]
    # Every drag moves the pointer inwards, so each edge shrinks the window by the drag distance.
    ok(w[0] == w0 - 90, "right edge -90: width %d -> %d" % (w0, w[0]))
    ok(h[1] == h[0] - 60, "bottom edge -60: height %d -> %d" % (h[0], h[1]))
    ok(w[2] == w[1] - 50, "left edge +50: width %d -> %d" % (w[1], w[2]))
    ok(h[3] == h[2] - 40, "top edge +40: height %d -> %d" % (h[2], h[3]))

last = drags[-1] if drags else None
if last and last[5] != "":
    req, app, unl = int(last[5]), int(last[6]), int(last[7])
    ok(req >= 150, "targets queued by the pointer: %d (burst of 240 moves)" % req)
    # QEMU HMP moves can arrive more than 16 ms apart, so coalescing is not guaranteed to show up here: only bound it.
    ok(0 < app <= req, "applied %d resizes for %d queued targets (never more than queued)" % (app, req))
    ok(unl == 0, "applies outside the compose lock: %d" % unl)
else:
    ok(False, "gezogen line carries no req/app/unl counters (old kernel)")

print("RESIZEBURST: %d failed" % failed)
sys.exit(1 if failed else 0)
