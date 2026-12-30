#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reads the serial log of a wlzc run and prints per-commit costs of the Wayland display path.

usage: zcstat.py <serial.txt> [check]

Every phase has two /proc/frames snapshots (`<phase>.begin`, `<phase>.end`); the per-commit figures are the counter
differences divided by the commit count. With `check` the thresholds of the zero-copy work are enforced: one line
`OK <name>` or `FAIL <name>` per check, exit 1 when one failed.
"""
import re
import sys

SMALL, SCATTER = 32, 16
LAYER_BLITS_MAX = 64  # one middle block plus the rows of two 12 px corner radii, with room for a split per side
# Three rectangles plus the one self-healing full commit wayd makes every 240 commits (wl_damage.FULL_EVERY), 5 % slack.
CULLED_MIN_PX = 500  # of the 1024 px a small commit damages; the rest sits in the corner margin the cull keeps clear
PHASES = ("full", "small", "scatter", "layer_full", "layer_small")


def read_log(path):
    text = open(path, "rb").read().decode("latin-1")
    snaps, facts = {}, {}
    for line in text.replace("\r", "").split("\n"):
        m = re.search(r"wlzc: (\w+)\.(begin|end) frames\.(\w+\.\w+) (\d+)", line)
        if m:
            snaps.setdefault((m.group(1), m.group(2)), {})[m.group(3)] = int(m.group(4))
            continue
        m = re.search(r"wlzc: ([\w.]+)=(\d+)", line)
        if m:
            facts[m.group(1)] = int(m.group(2))
    return snaps, facts


def per_commit(snaps, facts, phase):
    begin, end = snaps.get((phase, "begin")), snaps.get((phase, "end"))
    n = facts.get(phase + ".commits", 0)
    if not begin or not end or n == 0:
        return None
    return {key: (end[key] - begin[key]) / n for key in end if key in begin}


def report(snaps, facts):
    table = {}
    for phase in PHASES:
        row = per_commit(snaps, facts, phase)
        table[phase] = row
        if row is None:
            print("MISSING phase %s" % phase)
            continue
        print("%-11s blits/commit %.2f  copied px/commit %.0f  composes/commit %.2f  copy us %.1f  compose us %.1f  "
              "frame us %.1f  culled px %.0f  commit ms %.2f"
              % (phase, row["blit.calls"], row["blit.px"], row["blit.composes"], row["blit.copy_us"],
                 row["blit.compose_us"], row["comp.us"], row["comp.culled_px"],
                 facts.get(phase + ".ms", 0) / facts[phase + ".commits"]))
    if "paced.frames" in facts and facts.get("paced.ms"):
        print("paced    %d callbacks in %d ms = %.1f per second" % (facts["paced.frames"], facts["paced.ms"],
                                                                  facts["paced.frames"] * 1000.0 / facts["paced.ms"]))
    if "hidden.callbacks" in facts:
        print("hidden   frame callbacks while minimized: %d" % facts["hidden.callbacks"])
    return table


def check(table, facts):
    failed = 0

    def verdict(name, good):
        nonlocal failed
        print(("OK   " if good else "FAIL ") + name)
        failed += 0 if good else 1

    full, small, scatter = table["full"], table["small"], table["scatter"]
    if not (full and small and scatter):
        verdict("all three phases measured", False)
        return 1
    width, height = facts.get("width", 0), facts.get("height", 0)
    scatter_px_max = (3 * SCATTER * SCATTER + width * height / 100) * 1.05
    layer = table["layer_full"]
    verdict("an ARGB layer with rounded corners is copied as row blocks, not painted pixel by pixel (%.0f px)"
            % (layer["blit.px"] if layer else 0), bool(layer) and layer["blit.px"] >= width * height * 0.99)
    verdict("the plain rows of that layer leave as blocks, only the corner rows are split (%.0f blits)"
            % (layer["blit.calls"] if layer else -1), bool(layer) and layer["blit.calls"] <= LAYER_BLITS_MAX)
    verdict("full damage copies the whole surface once (%.0f px)" % full["blit.px"],
            width * height * 0.99 <= full["blit.px"] <= width * height * 1.01)
    verdict("small damage copies only the rectangle (%.0f px)" % small["blit.px"],
            small["blit.px"] <= SMALL * SMALL * 1.5)
    verdict("scattered damage copies only the three rectangles (%.0f px)" % scatter["blit.px"],
            scatter["blit.px"] <= scatter_px_max)
    verdict("one compose per commit (%.2f)" % scatter["blit.composes"], scatter["blit.composes"] <= 1.05)
    verdict("an opaque window over the damage: no desktop or lower window painted (%.0f px culled per commit)"
            % small["comp.culled_px"], small["comp.culled_px"] >= CULLED_MIN_PX)
    paced = facts.get("paced.frames", 0) * 1000.0 / max(facts.get("paced.ms", 1), 1)
    verdict("frame callbacks follow the 60 Hz vblank pace (%.1f per second)" % paced, 0 < paced <= 62.0)
    verdict("no frame callback while the window is minimized (%d)" % facts.get("hidden.callbacks", -1),
            facts.get("hidden.callbacks", -1) == 0)
    return failed


def main():
    snaps, facts = read_log(sys.argv[1])
    table = report(snaps, facts)
    if len(sys.argv) > 2 and sys.argv[2] == "check":
        sys.exit(1 if check(table, facts) else 0)


main()
