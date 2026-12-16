#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <seed.conf> <final.conf> <seed_taskbar_alpha> <seed_window_alpha>

Exit 0 when taskbar_alpha and radius were saved (taskbar_alpha differs from the seed, radius differs from the default 8) and
shape, dark_scheme and accent equal the seed values."""
import sys

KEPT_KEYS = ("shape", "dark_scheme", "accent")
DEFAULT_RADIUS = "8"  # live radius when /etc/theme.conf has no radius line


def parse(path):
    values = {}
    try:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        return values
    for line in lines:
        if "=" in line and not line.startswith("#"):
            key, _, value = line.partition("=")
            values[key.strip()] = value.strip()
    return values


def main():
    seed, final = parse(sys.argv[1]), parse(sys.argv[2])
    seed_tba = sys.argv[3]
    problems = []
    if not final:
        problems.append("final conf empty")
    if final.get("taskbar_alpha", seed_tba) == seed_tba:
        problems.append("taskbar_alpha unchanged (%s)" % final.get("taskbar_alpha"))
    if final.get("radius", DEFAULT_RADIUS) == DEFAULT_RADIUS:
        problems.append("radius unchanged (%s)" % final.get("radius"))
    for key in KEPT_KEYS:
        if final.get(key) != seed.get(key):
            problems.append("%s %s -> %s" % (key, seed.get(key), final.get(key)))
    summary = "taskbar_alpha=%s radius=%s shape=%s dark_scheme=%s accent=%s" % (
        final.get("taskbar_alpha"), final.get("radius"), final.get("shape"), final.get("dark_scheme"), final.get("accent"))
    if problems:
        print("%s [%s]" % (summary, "; ".join(problems)))
        return 1
    print(summary)
    return 0


sys.exit(main())
