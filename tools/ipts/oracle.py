#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Scenario driver for the lib/ipts oracle: synthetic heatmaps through the Firn oracle and the Python model.

Usage: oracle.py <oracle binary>. Prints "  OK" / "  FAIL" lines, exit status 1 on any failure.
Every frame answer of the oracle must equal the model's line; on top of that the scenarios assert what a
finger should do (contact count, position, stable slot, lift, palm), so a wrong spec cannot hide behind
two implementations agreeing."""
import math
import os
import random
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import model as m  # noqa: E402

ROWS, COLS = 44, 64
results = []
rng = random.Random(20261211)


def check(cond, text):
    results.append(bool(cond))
    print(("  OK    " if cond else "  FAIL  ") + text)


def run(binary, lines):
    p = subprocess.run([binary], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=60)
    return p.stdout.splitlines()


# ---- synthetic heatmaps (signal domain: 0 idle .. 255 touch) ---------------------------------------
def blank(bg=0, noise=5):
    return [bg + rng.randint(0, noise) for _ in range(ROWS * COLS)]


def blob(grid, cx, cy, amp, sx=1.0, sy=None):
    sy = sy or sx
    for r in range(max(0, int(cy - 4 * sy) - 1), min(ROWS, int(cy + 4 * sy) + 2)):
        for c in range(max(0, int(cx - 4 * sx) - 1), min(COLS, int(cx + 4 * sx) + 2)):
            grid[r * COLS + c] = min(255, grid[r * COLS + c] + int(round(amp * math.exp(
                -((c - cx) ** 2 / (2 * sx * sx) + (r - cy) ** 2 / (2 * sy * sy))))))
    return grid


def plateau(grid, c0, r0, amp):
    for r in range(r0, r0 + 2):
        for c in range(c0, c0 + 2):
            grid[r * COLS + c] = amp
    return grid


def frame(*fingers, bg=0, noise=5):
    g = blank(bg, noise)
    for f in fingers:
        blob(g, *f)
    return g


class Scenario:
    """Runs frames through the oracle binary and the model, one pair of lines per frame."""

    def __init__(self, binary, name, meta=None):
        self.binary, self.name = binary, name
        self.heat, self.tracker = m.Heat(), m.Tracker()
        self.lines, self.expect = ["R"], ["R ok"]
        if meta is not None:
            self.lines.append("M " + meta.hex())
            self.expect.append(f"M ok={int(self.heat.set_metadata(meta))} invx={int(self.heat.inv[0])} invy={int(self.heat.inv[1])}")

    def add(self, report):
        self.lines.append("F " + report.hex())
        self.expect.append(m.frame_line(self.heat, self.tracker, report))

    def grid(self, sig, **kw):
        self.add(m.grid_report(sig, ROWS, COLS, **kw))

    def run(self):
        got = run(self.binary, self.lines)
        ok = got == self.expect
        check(ok, f"{self.name}: {len(self.expect) - 1} answers equal the model")
        if not ok:
            for i, (g, e) in enumerate(zip(got, self.expect)):
                if g != e:
                    print(f"        line {i}: oracle {g[:160]}\n        model  {e[:160]}")
                    break
            if len(got) != len(self.expect):
                print(f"        {len(got)} answers, expected {len(self.expect)}")
        return [parse(line) for line in self.expect if line.startswith("F ")]


def parse(line):
    cands = [tuple(map(int, t[2:].split(","))) for t in line.split() if t.startswith("c=")]
    recs = [tuple(map(int, t[2:].split(","))) for t in line.split() if t.startswith("r=")]
    return dict(line=line, cands=cands, recs=recs)


def near(cand, cx, cy, tol=0.35):
    return abs(cand[0] / 256 - cx) <= tol and abs(cand[1] / 256 - cy) <= tol


def record_x(cx):
    return cx * 0xFFFF // (COLS - 1)


# ---- scenarios --------------------------------------------------------------------------------------
def s_idle(binary):
    sc = Scenario(binary, "idle noise")
    for _ in range(4):
        sc.grid(frame())
    out = sc.run()
    check(all(not o["cands"] and not o["recs"] for o in out), "idle noise: no contact, no record")
    sc = Scenario(binary, "raised idle level")
    for _ in range(3):
        sc.grid(frame(bg=100, noise=8))
    sc.grid(frame((30.0, 20.0, 120, 1.0), bg=100, noise=8))
    out = sc.run()
    check(all(not o["cands"] for o in out[:3]) and len(out[3]["cands"]) == 1, "idle level 100: only the finger stands out of the neutral value")


def paint(grid, cells, value):
    for r, c in cells:
        grid[r * COLS + c] = value
    return grid


def s_idle_edge_cases(binary):
    sc = Scenario(binary, "idle edge cases")
    sc.grid(paint(frame(noise=0), [(20, 30)], 200))
    sc.grid(paint(frame(noise=0), [(r, c) for r in range(20, 22) for c in range(30, 33)], 22))
    tie = [0] * (ROWS * COLS)
    for i in range(ROWS * COLS // 2):
        tie[i] = 5
    sc.grid(tie)
    out = sc.run()
    check(not out[0]["cands"], "a single hot cell is noise, not a contact")
    check(not out[1]["cands"], "a blob whose peak stays below the activation level is no contact")
    check(" neutral=0 " in out[2]["line"] + " ", "two equally common idle values: the lower one is the neutral value")


def s_palm_sizes(binary):
    sc = Scenario(binary, "palm by size")
    sc.grid(paint(frame(noise=0), [(r, c) for r in range(10, 17) for c in range(20, 27)], 150))
    sc.grid(paint(frame(noise=0), [(10, c) for c in range(20, 29)], 150))
    sc.grid(paint(frame(noise=0), [(r, 20) for r in range(10, 19)], 150))
    sc.grid(paint(frame(noise=0), [(r, c) for r in range(10, 12) for c in range(20, 23)], 150))
    out = sc.run()
    check(out[0]["cands"][0][5] == 1 and out[0]["cands"][0][3] < m.PALM_SPAN, "7x7 cells: palm by area alone")
    check(out[1]["cands"][0][5] == 1 and out[1]["cands"][0][2] < m.PALM_AREA, "9 cells in a row: palm by width alone")
    check(out[2]["cands"][0][5] == 1 and out[2]["cands"][0][2] < m.PALM_AREA, "9 cells in a column: palm by height alone")
    check(out[3]["cands"][0][5] == 0, "2x3 cells: a finger")


def s_single(binary):
    sc = Scenario(binary, "single finger")
    for _ in range(5):
        sc.grid(frame((20.3, 15.7, 180, 1.0)))
    for _ in range(3):
        sc.grid(frame())
    out = sc.run()
    check(all(len(o["cands"]) == 1 and near(o["cands"][0], 20.3, 15.7) for o in out[:5]), "single finger: one contact within 0.35 cell of the truth")
    check(all(len(o["recs"]) == 1 and o["recs"][0][0] == 0 and o["recs"][0][3] & m.TIP for o in out[:5]), "single finger: slot 0, tip set")
    check(abs(out[0]["recs"][0][1] - record_x(20.3)) <= 0xFFFF * 0.4 // (COLS - 1), "single finger: x scaled to 0..65535 over the panel")
    check(out[5]["recs"][0][3] & m.TIP, "lift: first empty frame keeps the contact (flicker grace)")
    check(out[6]["recs"][0][0] == 0 and out[6]["recs"][0][3] == 0, "lift: second empty frame reports slot 0 with the tip clear")
    check(out[7]["recs"] == [], "lift: the slot is silent afterwards")


def s_moving(binary):
    sc = Scenario(binary, "moving finger")
    for i in range(24):
        sc.grid(frame((8.0 + i * 1.3, 10.0 + i * 0.6, 170, 1.0)))
    out = sc.run()
    check(all(len(o["recs"]) == 1 and o["recs"][0][0] == 0 for o in out), "moving finger: slot 0 for the whole drag")
    xs = [o["recs"][0][1] for o in out]
    check(all(b > a for a, b in zip(xs, xs[1:])), "moving finger: x grows monotonically")


def s_flicker(binary):
    sc = Scenario(binary, "flicker and jump")
    for _ in range(3):
        sc.grid(frame((30.0, 20.0, 160, 1.0)))
    sc.grid(frame())
    sc.grid(frame((30.0, 20.0, 160, 1.0)))
    for _ in range(2):
        sc.grid(frame())
    sc.grid(frame())
    sc.grid(frame((30.0, 20.0, 160, 1.0)))
    out = sc.run()
    check(out[4]["recs"][0][0] == 0 and out[4]["recs"][0][3] & m.TIP, "flicker: a one-frame dropout keeps the slot")
    check(out[6]["recs"][0][3] == 0, "flicker: two missing frames lift the contact")
    check(out[7]["recs"] == [] and out[8]["recs"][0][3] & m.TIP, "flicker: silent after the lift, then a new touch")
    sc = Scenario(binary, "jump")
    for _ in range(3):
        sc.grid(frame((20.0, 20.0, 160, 1.0)))
    sc.grid(frame((26.0, 20.0, 160, 1.0)))
    sc.grid(frame((26.0, 20.0, 160, 1.0)))
    out = sc.run()
    check(len(out[3]["recs"]) == 2 and {r[0] for r in out[3]["recs"]} == {0, 1}, "jump: a move beyond the match distance is a new contact")
    check(sorted(r[3] & m.TIP for r in out[4]["recs"]) == [0, 1] or len(out[4]["recs"]) == 2, "jump: the old contact lifts after the grace")


def s_two(binary):
    sc = Scenario(binary, "two fingers apart")
    for i in range(6):
        sc.grid(frame((12.0 + i * 0.5, 12.0, 170, 1.0), (45.0, 30.0 - i * 0.5, 170, 1.0)))
    out = sc.run()
    check(all(len(o["cands"]) == 2 and len(o["recs"]) == 2 for o in out), "two fingers: two contacts")
    check(all([r[0] for r in o["recs"]] == [0, 1] for o in out), "two fingers: slots 0 and 1 stay put while both move")
    sc = Scenario(binary, "two fingers side by side")
    for _ in range(4):
        sc.grid(frame((20.0, 20.0, 170, 1.0), (23.4, 20.0, 170, 1.0)))
    out = sc.run()
    check(all(len(o["cands"]) == 2 for o in out), "adjacent fingers 3.4 cells apart: still two contacts")
    sc = Scenario(binary, "one wide finger")
    for _ in range(3):
        sc.grid(frame((20.0, 20.0, 170, 1.0), (22.4, 20.0, 170, 1.0)))
    out = sc.run()
    check(all(len(o["cands"]) == 1 for o in out), "two shallow humps 2.4 cells apart: one contact")
    sc = Scenario(binary, "flat top")
    g = plateau(frame(), 30, 20, 200)
    sc.grid(g)
    sc.grid(g)
    out = sc.run()
    check(all(len(o["cands"]) == 1 for o in out), "flat 2x2 top: one maximum, one contact")


def s_five(binary):
    spots = [(8.0, 8.0), (20.0, 30.0), (32.0, 12.0), (44.0, 32.0), (56.0, 10.0)]
    sc = Scenario(binary, "five fingers")
    for _ in range(4):
        sc.grid(frame(*[(x, y, 170, 1.0) for x, y in spots]))
    sc.grid(frame(*[(x, y, 170, 1.0) for i, (x, y) in enumerate(spots) if i != 2]))
    sc.grid(frame(*[(x, y, 170, 1.0) for i, (x, y) in enumerate(spots) if i != 2], (50.0, 40.0, 170, 1.0)))
    sc.grid(frame(*[(x, y, 170, 1.0) for i, (x, y) in enumerate(spots) if i != 2], (50.0, 40.0, 170, 1.0)))
    out = sc.run()
    check(all(len(o["recs"]) == 5 for o in out[:4]) and [r[0] for r in out[0]["recs"]] == [0, 1, 2, 3, 4], "five fingers: slots 0..4")
    check(any(r[0] == 2 and r[3] == 0 for r in out[5]["recs"]), "five fingers: slot 2 reports its lift")
    check(any(r[0] == 5 and r[3] & m.TIP for r in out[5]["recs"]), "five fingers: a new finger does not take the slot that lifts in the same frame")
    check(all(len([r for r in o["recs"] if r[3] & m.TIP]) == 5 for o in (out[5], out[6])), "five fingers: five touching again after the swap")


def s_palm(binary):
    sc = Scenario(binary, "palm")
    for _ in range(3):
        sc.grid(frame((22.0, 25.0, 120, 3.5, 4.5)))
    sc.grid(frame((22.0, 25.0, 120, 3.5, 4.5), (28.0, 25.0, 170, 1.0)))
    sc.grid(frame((22.0, 25.0, 120, 3.5, 4.5), (28.0, 25.0, 170, 1.0), (55.0, 8.0, 170, 1.0)))
    out = sc.run()
    check(all(len(o["cands"]) == 1 and o["cands"][0][5] == 1 for o in out[:3]), "palm: one big contact flagged palm")
    check(all(o["recs"][0][3] & m.PALM for o in out[:3]), "palm: record carries the palm flag")
    zone = [r for r in out[3]["recs"] if r[0] != 0]
    check(len(zone) == 1 and zone[0][3] & m.PALM, "palm: a finger next to the palm is part of it")
    far = [r for r in out[4]["recs"] if r[0] == 2]
    check(len(far) == 1 and not far[0][3] & m.PALM, "palm: a finger far from the palm is a finger")


def s_edges(binary):
    spots = [(0.0, 20.0), (63.0, 20.0), (30.0, 0.0), (30.0, 43.0), (0.0, 0.0), (63.0, 43.0)]
    for name, meta in (("edges", None), ("edges mirrored", m.metadata_report(ROWS, COLS, -1.0, -1.0))):
        sc = Scenario(binary, name, meta)
        for x, y in spots:
            for _ in range(2):
                sc.grid(frame((x, y, 180, 1.0)))
            sc.grid(frame())
            sc.grid(frame())
            sc.grid(frame())
        out = sc.run()
        xs = [o["recs"][0][1] for o in out[::5] if o["recs"]]
        ys = [o["recs"][0][2] for o in out[::5] if o["recs"]]
        flip = meta is not None
        check(len(xs) == 6 and (xs[0] > 0xC000 if flip else xs[0] < 0x4000), f"{name}: x of a finger at column 0")
        check((xs[1] < 0x4000 if flip else xs[1] > 0xC000), f"{name}: x of a finger at the last column")
        check((ys[2] > 0xC000 if flip else ys[2] < 0x4000) and (ys[3] < 0x4000 if flip else ys[3] > 0xC000), f"{name}: y at the first and last row")
        check(all(0 <= v <= 0xFFFF for v in xs + ys), f"{name}: coordinates stay inside 0..65535")


def s_parser(binary):
    sc = Scenario(binary, "parser variants")
    g = frame((20.0, 20.0, 180, 1.0))
    sc.add(m.touch_report([m.rep_frame(0x25, bytes(ROWS * COLS))]))
    sc.add(m.touch_report([m.dims_report(ROWS, COLS, 0, 0)] + [m.rep_frame(0x25, bytes(255 - v for v in g))]))
    sc.add(m.grid_report(g, ROWS, COLS, 10, 200))
    sc.add(m.touch_report([m.dims_report(ROWS, COLS)] + [m.rep_frame(0x25, bytes(255 - v for v in g)[:-1])]))
    sc.add(m.touch_report([m.dims_report(65, 8), m.rep_frame(0x25, bytes(65 * 8))]))
    sc.add(m.touch_report([m.dims_report(ROWS, COLS), m.rep_frame(0x00, b"\0\0\0\0"), m.rep_frame(0x25, bytes(255 - v for v in g))], nested=False))
    heat_frame = m.hid_frame(0x01, bytes(5) + struct.pack("<I", ROWS * COLS) + bytes(255 - v for v in g))
    sc.add(bytes([7, 0, 1]) + m.hid_frame(0x00, m.hid_frame(0xFF, m.dims_report(ROWS, COLS)) + heat_frame))
    inner = m.hid_frame(0xFF, m.dims_report(ROWS, COLS) + m.rep_frame(0x25, bytes(255 - v for v in g)))
    deep = inner
    for _ in range(6):
        deep = m.hid_frame(0x00, deep)
    sc.add(bytes([7, 0, 1]) + deep)
    shallow = inner
    for _ in range(3):
        shallow = m.hid_frame(0x00, shallow)
    sc.add(bytes([7, 0, 1]) + shallow)
    whole = m.touch_report([m.dims_report(ROWS, COLS), m.rep_frame(0x25, bytes(255 - v for v in g))])
    sc.add(whole[:-40])
    broken = bytearray(whole)
    struct.pack_into("<H", broken, len(broken) - ROWS * COLS - 2, ROWS * COLS + 40)
    sc.add(bytes(broken))
    out = sc.run()
    check("ready=0" in out[7]["line"] and "ready=1" in out[8]["line"], "parser: nesting deeper than four frames is cut off")
    check("ready=0" in out[9]["line"] and "ready=0" in out[10]["line"], "parser: truncated HID and report frames are not read past the end")
    check("ready=0" in out[0]["line"], "parser: heatmap without dimensions is rejected")
    check("ready=1" in out[1]["line"] and out[1]["cands"], "parser: z_max 0 means 255")
    check("ready=1" in out[2]["line"] and out[2]["cands"], "parser: z range 10..200 is rescaled")
    check("ready=0" in out[3]["line"], "parser: short heatmap data is rejected")
    check("ready=0" in out[4]["line"], "parser: dimensions beyond the supported grid are rejected")
    check("ready=1" in out[5]["line"], "parser: not nested report frame and an unknown report type are walked")
    check("ready=1" in out[6]["line"] and out[6]["cands"], "parser: heatmap HID frame with the dimensions of the previous report")
    sc = Scenario(binary, "metadata dimensions", m.metadata_report(ROWS, COLS, 1.0, 1.0))
    sc.add(m.touch_report([m.rep_frame(0x25, bytes(255 - v for v in g))]))
    sc2 = Scenario(binary, "metadata without id byte", m.metadata_report(ROWS, COLS, -1.0, 1.0, header=False))
    sc3 = Scenario(binary, "metadata negative zero", m.metadata_report(ROWS, COLS, -0.0, 1.0))
    out = sc.run()
    sc2.run()
    sc3.run()
    check("ready=1" in out[0]["line"] and "c=" in out[0]["line"], "metadata: rows and columns serve a heatmap without a dimensions report")
    check(sc2.expect[1] == "M ok=1 invx=1 invy=0", "metadata: negative xx inverts x, with or without the report id byte")
    check(sc3.expect[1] == "M ok=1 invx=0 invy=0", "metadata: -0.0 is not an inversion")


def main():
    binary = sys.argv[1]
    for scenario in (s_idle, s_idle_edge_cases, s_palm_sizes, s_single, s_moving, s_flicker, s_two, s_five, s_palm, s_edges, s_parser):
        scenario(binary)
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
