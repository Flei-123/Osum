#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

t = open(sys.argv[1], "rb").read().decode("latin1")
# A hover change repaints two list rows of the full page width (826x80); the gate looks for whole windows and pages.
LARGE_PX = 70000
phases = []
cur = {"rects": 0, "org": {}}
for line in t.splitlines():
    m = re.match(r"wm: frame n=(\d+)", line)
    if m:
        cur["n"] = int(m.group(1))
        phases.append(cur)
        cur = {"rects": 0, "org": {}}
        continue
    r = re.search(r"wm: crect (\d+) (\d+) (\d+) (\d+) ", line)
    if r:
        x0, y0, x1, y1 = (int(r.group(i)) for i in range(1, 5))
        if (x1 - x0) * (y1 - y0) > LARGE_PX:
            cur["rects"] += 1
            cur["org"][(x0, y0)] = cur["org"].get((x0, y0), 0) + 1
bad = 0
names = ["boot rest", "Settings opens", "pointer over Settings", "maximise", "pointer over maximised Settings"]
for i, p in enumerate(phases):
    print("  phase %d %-32s frames=%s composed_large_rects=%d origins=%s" %
          (i + 1, names[i] if i < len(names) else "?", p["n"], p["rects"], sorted(p["org"].items(), key=lambda kv: -kv[1])[:3]))
if len(phases) < 5:
    print("  FAIL  only %d phases measured" % len(phases))
    sys.exit(1)
NOISE = {(24, 40), (24, 0), (0, 40), (0, 760), (1092, 16)}
for i in (2, 4):
    p = phases[i]
    mine = max([v for k, v in p["org"].items() if k not in NOISE] or [0])
    ok = mine * 100 <= max(p["n"], 1)
    print("  %s  %s: %d composed large rects of the busiest window in %d frames (need <= 1 per 100)" %
          ("OK  " if ok else "FAIL", names[i], mine, p["n"]))
    bad += 0 if ok else 1

def ppm(path):
    d = open(path, "rb").read()
    parts = d.split(b"\n", 3)
    w, h = (int(v) for v in parts[1].split())
    return w, h, parts[3]
try:
    w, h, px = ppm(sys.argv[2])
    def lum(x, y):
        o = (y * w + x) * 3
        return sum(px[o:o + 3]) // 3
    pts = [(1100, 300), (1100, 500), (640, 745), (300, 750)]
    ls = [lum(x, y) for x, y in pts]
    ok = min(ls) >= 180
    print("  %s  maximised Settings covers the old right/bottom strips: luminance %s (need all >= 180)" % ("OK  " if ok else "FAIL", ls))
    bad += 0 if ok else 1
except Exception as e:
    print("  FAIL  screenshot unreadable: %s" % e)
    bad += 1
sys.exit(1 if bad else 0)
