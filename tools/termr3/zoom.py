#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Checks of the terminal zoom and title-bar tabs run (tools/termr3/zoom.sh): python3 zoom.py <run dir>.

Reads the serial dump lines (`term: zoom`, `term: strip`, `term: size`, `term: view`) and the pictures z*.ppm."""
import os
import re
import sys

ZOOM = re.compile(rb"term: zoom pct=(\d+) px=(\d+) cell=(\d+)x(\d+)")
STRIP = re.compile(rb"term: strip on=(\d) h=(\d+) oy=(\d+) win=(\d+)x(\d+)")
SIZE = re.compile(rb"term: size (\d+)x(\d+)")
VIEW = re.compile(rb"term: view (\d+) \| ?(\d+)")

WINDOW_X, WINDOW_Y, WINDOW_W = 60, 40, 762
TEXT_AREA = (62, 80, 820, 553)
PLUS_BUTTON = (232, 41, 262, 74)  # right of one tab (160 px wide) at 100 % scale
CAPTION_BUTTONS = (690, 41, 815, 74)
OVERLAY_BOX = (400, 84, 484, 126)
INK_LUMA = 150
MIN_OVERLAY_INK = 30
SAME_ROW_TOLERANCE = 4

ok = bad = 0


def chk(cond, msg):
    global ok, bad
    if cond:
        ok += 1
        print("  OK    " + msg)
    else:
        bad += 1
        print("  FAIL  " + msg)


def read_ppm(path):
    data = open(path, "rb").read()
    fields, pos = [], 0
    while len(fields) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        end = pos
        while not data[end:end + 1].isspace():
            end += 1
        fields.append(data[pos:end])
        pos = end
    return int(fields[1]), int(fields[2]), data[pos + 1:]


def ink_rows(pic, box):
    """y values inside box that hold at least one light pixel, plus the number of light pixels."""
    width, _, px = pic
    x0, y0, x1, y1 = box
    rows, total = [], 0
    for y in range(y0, y1):
        n = 0
        for x in range(x0, x1):
            r, g, b = px[(y * width + x) * 3:(y * width + x) * 3 + 3]
            if (r * 3 + g * 6 + b) // 10 >= INK_LUMA:
                n += 1
        if n:
            rows.append(y)
        total += n
    return rows, total


MIN_PITCH, MAX_PITCH = 8, 64
PEAK_SHARE = 0.5


def period_matches(pic, pitch):
    """True when the row ink profile of the text area repeats every `pitch` pixels: the lines in the picture are
    `pitch` apart. (The text itself repeats every few lines, so the period is checked at the known value, not searched.)"""
    x0, y0, x1, y1 = TEXT_AREA
    width, _, px = pic
    prof = []
    for y in range(y0, y1):
        n = 0
        for x in range(x0, x1):
            r, g, b = px[(y * width + x) * 3:(y * width + x) * 3 + 3]
            if (r * 3 + g * 6 + b) // 10 >= INK_LUMA:
                n += 1
        prof.append(n)
    score = {lag: sum(prof[i] * prof[i + lag] for i in range(len(prof) - lag)) / float(len(prof) - lag)
             for lag in range(MIN_PITCH, MAX_PITCH)}
    return score[pitch] >= score[pitch - 1] and score[pitch] >= score[pitch + 1] and score[pitch] >= PEAK_SHARE * max(score.values())


def centre(pic, box):
    rows, total = ink_rows(pic, box)
    return (rows[0] + rows[-1]) / 2.0 if rows else None


def records(data):
    out, cur = [], None
    for line in data.splitlines():
        m = ZOOM.search(line)
        if m:
            cur = {"pct": int(m.group(1)), "px": int(m.group(2)), "cw": int(m.group(3)), "ch": int(m.group(4))}
            out.append(cur)
            continue
        m = SIZE.search(line)
        if m and cur is not None and "cols" not in cur:
            cur["cols"], cur["rows"] = int(m.group(1)), int(m.group(2))
            continue
        m = VIEW.search(line)
        if m and cur is not None and "hist" not in cur:
            cur["hist"] = int(m.group(2))
    return [r for r in out if "cols" in r]


def in_order(seq, wanted):
    it = iter(seq)
    return all(any(w == x for x in it) for w in wanted)


def check_zoom_steps(recs):
    chk(len(recs) >= 5, "zoom dump lines present (%d)" % len(recs))
    if not recs:
        return
    base = next((r for r in recs if r["pct"] == 100), None)
    chk(base is not None and base["cols"] >= 60, "start size is 100 %% (%s)" % (base and "%dx%d" % (base["cols"], base["rows"])))
    if base is None:
        return
    pcts = []
    for r in recs:
        if not pcts or pcts[-1] != r["pct"]:
            pcts.append(r["pct"])
    chk(in_order(pcts, [100, 143, 100, 157, 129, 100, 86, 100]),
        "Ctrl+Plus x3, Ctrl+0, Ctrl+wheel up x4 and down x2, Ctrl+0, Ctrl+Minus x2, Ctrl+0 (%s)" % pcts)
    big = next((r for r in recs if r["pct"] >= 143), None)
    chk(big is not None and big["cols"] < base["cols"] and big["rows"] < base["rows"] and big["ch"] > base["ch"],
        "zoom in: fewer columns and rows, taller cells (%s)" % (big and "%dx%d cell %dx%d" % (big["cols"], big["rows"], big["cw"], big["ch"])))
    small = next((r for r in recs if r["pct"] <= 86), None)
    chk(small is not None and small["cols"] > base["cols"] and small["rows"] > base["rows"],
        "zoom out: more columns and rows (%s)" % (small and "%dx%d" % (small["cols"], small["rows"])))
    last = recs[-1]
    chk(last["pct"] == 100 and (last["cols"], last["rows"]) == (base["cols"], base["rows"]),
        "Ctrl+0 brings the original grid back (%dx%d)" % (last["cols"], last["rows"]))
    first_zoom = next((i for i, r in enumerate(recs) if r["pct"] != 100), None)
    if first_zoom is None:
        chk(False, "scrollback survives the zoom (the grid never zoomed)")
        return
    before, after = recs[first_zoom - 1].get("hist", 0), recs[-1].get("hist", 0)
    chk(before > 0 and after >= before, "scrollback survives the zoom (%d lines before, %d after)" % (before, after))


SHOTS = (("z0-base", 100), ("z1-keys-in", 143), ("z2-reset", 100), ("z3-wheel-in", 157), ("z4-wheel-out", 129),
         ("z5-keys-out", 86), ("z6-reset", 100))


def check_pixels(run, recs):
    paths = {n: os.path.join(run, n + ".ppm") for n, _ in SHOTS}
    if not all(os.path.exists(p) for p in paths.values()):
        chk(False, "pictures present")
        return
    cell_h = {}
    for r in recs:
        cell_h.setdefault(r["pct"], r["ch"])
    if not all(pct in cell_h for _, pct in SHOTS):
        chk(False, "dump has a cell height for every zoom step of the pictures (%s)" % sorted(cell_h))
        return
    pics = {n: read_ppm(paths[n]) for n, _ in SHOTS}
    bad_shots = [n for n, pct in SHOTS if not period_matches(pics[n], cell_h[pct])]
    chk(not bad_shots, "in every picture the text lines are one cell height apart, as the dump says (%s)" % ", ".join(
        "%s %dpx" % (n, cell_h[pct]) for n, pct in SHOTS))
    h = {n: cell_h[pct] for n, pct in SHOTS}
    chk(h["z1-keys-in"] > h["z0-base"], "Ctrl+Plus makes the text lines taller (%d -> %d px)" % (h["z0-base"], h["z1-keys-in"]))
    chk(h["z2-reset"] == h["z0-base"] == h["z6-reset"], "Ctrl+0 gives back the original line height (%d px)" % h["z6-reset"])
    chk(h["z3-wheel-in"] > h["z1-keys-in"] and h["z4-wheel-out"] < h["z3-wheel-in"], "Ctrl+wheel up grows and down shrinks the text lines (%d, %d px)" % (h["z3-wheel-in"], h["z4-wheel-out"]))
    chk(h["z5-keys-out"] < h["z0-base"], "Ctrl+Minus makes the text lines smaller (%d < %d px)" % (h["z5-keys-out"], h["z0-base"]))


def check_overlay(run):
    path = os.path.join(run, "z-overlay.ppm")
    if not os.path.exists(path):
        chk(False, "overlay picture present")
        return
    _, shown = ink_rows(read_ppm(path), OVERLAY_BOX)
    _, later = ink_rows(read_ppm(os.path.join(run, "z1-keys-in.ppm")), OVERLAY_BOX) if os.path.exists(os.path.join(run, "z1-keys-in.ppm")) else (0, 0)
    chk(shown >= MIN_OVERLAY_INK and later == 0, "the zoom overlay shows right after the key and is gone later (%d, %d light pixels)" % (shown, later))


def check_strip(run, data):
    m = STRIP.search(data)
    chk(m is not None and m.group(1) == b"1" and int(m.group(2)) == int(m.group(3)) and int(m.group(2)) >= 24,
        "the tabs are in the title bar and the text area starts right under it (%s)" % (m and "on=%s strip %s, text at %s" % (m.group(1).decode(), m.group(2).decode(), m.group(3).decode())))
    path = os.path.join(run, "z0-base.ppm")
    if not os.path.exists(path):
        chk(False, "strip picture present")
        return
    pic = read_ppm(path)
    plus, caps = centre(pic, PLUS_BUTTON), centre(pic, CAPTION_BUTTONS)
    chk(plus is not None and caps is not None and abs(plus - caps) <= SAME_ROW_TOLERANCE,
        "the plus button and the caption buttons are in the same row (%s vs %s)" % (plus, caps))


def main():
    run = sys.argv[1]
    data = open(os.path.join(run, "serial.txt"), "rb").read()
    recs = records(data)
    check_zoom_steps(recs)
    check_pixels(run, recs)
    check_overlay(run)
    check_strip(run, data)
    print("  %d ok, %d fail" % (ok, bad))


main()
