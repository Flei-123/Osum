#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

PAD = 16
ROW_H = 48
VIEW_H = 312
HEAD_TILE_H = 44
CHECK_H = 28
BTN_H = 32
KEYS = {"back": 40, "pw": 41, "next": 42, "cancel": 45, "refresh": 49, "auto": 57, "go": 58, "forget": 59,
        "row0": 100, "phead": 69, "show": 44}


def snapshots(lines):
    snaps = []
    for l in lines:
        m = re.match(r"qsnet: page h=(\d+)", l)
        if m:
            snaps.append({"h": int(m.group(1)), "box": {}})
            continue
        m = re.match(r"qsnet: box k=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", l)
        if m and snaps:
            k, x, y, w, h = (int(v) for v in m.groups())
            snaps[-1]["box"][k] = (x, y, w, h)
    return snaps


def main():
    serial = open(sys.argv[1], "rb").read().decode("latin1")
    sc = int(sys.argv[2])
    lines = serial.splitlines()
    out = []

    def ok(c, msg):
        out.append(("OK    " if c else "FAIL  ") + msg)

    snaps = snapshots(lines)
    ok(len(snaps) >= 5, "%d page snapshots reported" % len(snaps))
    rows_of = lambda s: sorted(k for k in s["box"] if KEYS["row0"] <= k < KEYS["row0"] + 32)
    scroll = [s for s in snaps if len(rows_of(s)) >= 2 and KEYS["phead"] not in s["box"]]
    ok(bool(scroll), "a long list shows several rows inside the scroll pane")
    if scroll:
        rows = rows_of(scroll[0])
        ok(2 <= len(rows) <= 8, "%d rows built for the view of a long list" % len(rows))
        for k in rows:
            ok(scroll[0]["box"][k][3] == ROW_H * sc, "row key %d is %d px high" % (k, ROW_H))
    uneven = [s for s in snaps if len({(s["box"][k][0], s["box"][k][2]) for k in rows_of(s)}) > 1]
    ok(not uneven, "every row shares one x and one width (%d uneven snapshots)" % len(uneven))
    fake = int(sys.argv[3]) if len(sys.argv) > 3 else 14
    last = KEYS["row0"] + fake - 1
    ok(any(last in rows_of(s) for s in snaps), "scrolling reaches the last network (key %d)" % last)
    picks = [int(m.group(1)) for m in (re.match(r"qsnet: pick=(\d+)", l) for l in lines) if m]
    ok(12 in picks, "a click on network 12 picks rank 12 (picks %s)" % picks)
    ups = [int(m.group(1)) for m in (re.match(r"qsnet: scroll first=(\d+) units=(\d+)", l) for l in lines) if m]
    ok(any(u > 0 for u in ups), "the wheel moved the first built unit (%s)" % ups[:6])
    ok(bool(ups) and ups[-1] == 0 or 0 in ups[1:], "scrolling back returns to the first row")
    for s in snaps:
        b = s["box"]
        if KEYS["refresh"] in b:
            x, y, w, h = b[KEYS["refresh"]]
            if abs(y + h + PAD * sc - s["h"]) > 2 * sc:
                ok(False, "page height %d != footer bottom %d + padding" % (s["h"], y + h))
                break
    else:
        ok(True, "every page height equals footer bottom plus padding (no empty space, no cut-off)")
    runs = 0
    inside = False
    for s in snaps:
        has = KEYS["phead"] in s["box"]
        if has and not inside:
            runs += 1
        inside = has
    ok(runs >= 5, "panels open and collapse again (%d separate openings)" % runs)
    pw = [s for s in snaps if KEYS["pw"] in s["box"] and KEYS["phead"] in s["box"]]
    ok(bool(pw), "an unknown network opens a password panel inside the list")
    if pw:
        b = pw[0]["box"]
        ok(KEYS["auto"] in b and KEYS["next"] in b and KEYS["cancel"] in b, "panel holds auto-connect, Next and Cancel")
        ok(b[KEYS["phead"]][3] == HEAD_TILE_H * sc, "panel head is %d px high" % (HEAD_TILE_H * sc))
        ok(b[KEYS["auto"]][3] == CHECK_H * sc, "auto-connect check is %d px high" % (CHECK_H * sc))
        ok(b[KEYS["next"]][3] == BTN_H * sc and b[KEYS["cancel"]][3] == BTN_H * sc, "panel buttons are %d px high" % (BTN_H * sc))
        ok(b[KEYS["next"]][0] < b[KEYS["cancel"]][0], "Next sits left of Cancel")
        foot = b.get(KEYS["refresh"])
        ok(foot is not None and b[KEYS["next"]][1] + b[KEYS["next"]][3] <= foot[1], "panel ends above the footer")
    sv = [s for s in snaps if KEYS["go"] in s["box"] and KEYS["forget"] in s["box"] and KEYS["pw"] not in s["box"]]
    ok(bool(sv), "a saved network opens a panel with Connect and Forget and no password field")
    if sv:
        b = sv[0]["box"]
        ok(KEYS["auto"] in b, "the saved panel has the auto-connect check")
        ok(abs(b[KEYS["go"]][2] - b[KEYS["forget"]][2]) <= 1 * sc, "Connect and Forget share the width")
    for pat, what in ((r"qsnet: password short", "a short password is refused"),
                      (r"qsnet: auto=0", "the auto-connect check changes the profile"),
                      (r"qsnet: forget", "Forget removes the profile"),
                      (r"qsnet: activate rc=0", "Connect activates a saved profile")):
        ok(any(re.match(pat, l) for l in lines), what)
    print("\n".join(out))
    return 0 if all(o.startswith("OK") for o in out) else 1


sys.exit(main())
