#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re, sys, os

cfg, serial, outdir = sys.argv[1:4]
txt = open(serial, "rb").read().decode("latin1")
txt = re.sub(r"(?<=[^\n])wm: schlieren grow=\d+ alpha=\d+ blur=\d+ aus=\d+ unterpx=\d+\n", "", txt)
fails = 0


def ok(c, m):
    global fails
    print(("  OK    " if c else "  FAIL  ") + m)
    if not c:
        fails += 1


lay_re = re.compile(r"settings: layout nav=(\d+) detail=(\d+) scroll=(\d+) content=(\d+) view=(\d+) off=(\d+)(?: last=(\d+))?")
rect_re = re.compile(r"settings: rect name=(\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
lays = []
rects = {}
for ln in txt.splitlines():
    m = rect_re.search(ln)
    if m:
        n = m.group(1)
        if n == "waa":
            rects = {}
        rects[n] = tuple(int(m.group(i)) for i in range(2, 6))
        continue
    m = lay_re.search(ln)
    if m:
        lays.append(tuple(int(m.group(i)) for i in range(1, 7)) + (dict(rects), int(m.group(7) or 0)))

ok(len(lays) > 0, "layout lines reported (%d)" % len(lays))
if not lays:
    print("SETTINGSNARROW %s: no layout lines" % cfg)
    sys.exit(1)
ok(not re.search(r"CRASH|EXCEPTION", txt), "no crash lines")

mutant = cfg.startswith("mut-")
nav = cfg.split("-")[-1].startswith("nav")
first = lays[0]
ok(first[0] == (1 if nav else 0), "first report: navigation mode %s" % ("on" if nav else "off"))
ok(first[2] == 1, "first report: scrolling areas on (scroll=1)")

if nav:
    lst = [l for l in lays if l[1] == 0]
    pg = [l for l in lays if l[1] == 1]
    ok(len(lst) > 0 and lst[0][0] == 1, "list view shown first")
    ok(any(l[3] > l[4] > 0 for l in lst), "list is longer than the window (content > view) and scrolls")
    ok(any(l[5] > 0 for l in lst), "wheel over the list scrolled it (off > 0)")
    ok(len(pg) > 0, "picking 'Updates' opened the page (detail=1)")
    ok(any(l[3] > 0 and l[4] > 0 for l in pg), "page reports content and view sizes")
    long_page = any(l[3] > l[4] for l in pg)
    ok(long_page, "page is longer than the window (content > view)")
    ok(any(l[5] > 0 for l in pg), "wheel over the page scrolled it (off > 0)")
    offs = [l[5] for l in pg]
    tail = offs[-6:]
    rises = sum(1 for i in range(len(tail) - 1) if tail[i] < tail[i + 1])
    falls = sum(1 for i in range(len(tail) - 1) if tail[i] > tail[i + 1])
    maxoff = max((l[3] - l[4] for l in pg), default=0)
    seq_ok = len(offs) >= 4 and rises >= 2 and max(tail) > 0 and max(offs) <= maxoff
    ok(seq_ok, "Tab focus scrolled the page (reveal moves the pane while the focus walks, wrap optional: %s)" % tail)
    ok(lays[-1][1] == 0, "Back returned to the list (detail=0)")
    ok(any("whp" in l[6] for l in pg), "Back button reported on the page")
    pgr = [l[6] for l in pg if "waa" in l[6]]
    if pgr:
        r = pgr[0]
        if "waa" in r:
            wx, wy, ww, wh = r["waa"]
            sk = max(1, wx // 8)
            right = ww + 16 * sk
            bad = [n for n, (x, y, w, h) in r.items() if n != "waa" and w > 0 and x + w > right + 1]
            ok(not bad, "no reported control past the right edge (%s)" % ",".join(bad[:6]))
else:
    ok(first[0] == 0, "no navigation mode in an 800 point window")
    pg = [l for l in lays if l[3] > 0]
    ok(any(l[3] > 0 and l[4] > 0 for l in pg), "page area reports content and view sizes")
    if any(l[3] > l[4] for l in pg):
        ok(any(l[5] > 0 for l in pg), "page longer than the window scrolls with the wheel (off > 0)")
    else:
        ok(True, "page fits the window (no scrolling needed)")

# Scrolled to the end (off == content - view): the deepest control (last=, content coordinates) must end inside the window.
ends = [l for l in lays if l[3] > l[4] > 0 and l[5] == l[3] - l[4] and l[7] > 0]
cut = [l for l in ends if l[7] > l[5] + l[4] + 1]
ok(len(ends) > 0, "wheel reached the end of a scrolling area (%d reports)" % len(ends))
detail = "last=%s off+view=%s" % (cut[0][7], cut[0][5] + cut[0][4]) if cut else "%d end reports" % len(ends)
if pg:
    # wheel down to the end, then 40 notches back to the top; the Tab walk after it wraps to the first control, not to 0
    poffs = [l[5] for l in pg]
    pmax = max(l[3] - l[4] for l in pg)
    at_end = [i for i, o in enumerate(poffs) if pmax > 0 and o == pmax]
    ok(bool(at_end) and 0 in poffs[at_end[0] + 1:], "wheel in the middle of the page scrolled it to the end and back (%d..0)" % pmax)
if mutant:
    ok(len(cut) > 0, "counter-probe: box-only content height leaves the last control below the window (%s)" % detail)
else:
    ok(len(ends) > 0 and not cut, "last control completely inside the window at the end (%s)" % detail)

def ppm(n):
    p = os.path.join(outdir, n + ".ppm")
    return open(p, "rb").read() if os.path.exists(p) else None

names = ["00-start", "01-wheel1", "02-wheel2", "03-page", "04-page-wheel1", "05-page-wheel2", "06-back"]
got = [ppm(n) for n in names]
ok(all(g for g in got), "all pictures taken")
if all(got):
    if nav:
        ok(got[0] != got[3], "the page looks different from the list")
        ok(got[3] != got[4] or got[3] != got[5], "page picture changes with the wheel")
        ok(got[6] == got[0] or got[6] != got[3], "Back shows the list again")
print("SETTINGSNARROW %s: %s" % (cfg, "FAIL" if fails else "OK"))
sys.exit(1 if fails else 0)
