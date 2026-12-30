#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Median table of a rounds.sh run: every Osum kernel against both Linux sides."""
import glob
import math
import os
import statistics
import sys

LINUX_SIDES = ("linux-off", "linux-default")


def load(directory):
    values = {}
    for path in glob.glob(os.path.join(directory, "*-*.txt")):
        for line in open(path, errors="replace"):
            parts = line.split()
            if len(parts) < 4 or parts[0] != "S":
                continue
            try:
                value = float(parts[2])
            except ValueError:
                continue
            if value > 0:
                values.setdefault(parts[1], []).append(value)
    return {name: statistics.median(samples) for name, samples in values.items()}


def table_tests():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tests.tsv")
    return {line.split("\t")[0] for line in open(path) if line.strip()}


def summary(ratios):
    if not ratios:
        return "no data"
    mean = math.exp(sum(map(math.log, ratios)) / len(ratios))
    ahead = sum(r <= 1.0 for r in ratios)
    return "geomean %.2fx over %d tests, %d at or below 1x, %d above 2x" % (mean, len(ratios), ahead, sum(r > 2 for r in ratios))


def main():
    out = sys.argv[1]
    sides = {os.path.basename(d.rstrip("/")): load(d) for d in glob.glob(os.path.join(out, "*/"))}
    kernels = sorted(set(sides) - set(LINUX_SIDES))
    listed = table_tests()
    for kernel in kernels:
        for linux in LINUX_SIDES:
            base = sides.get(linux, {})
            ratio = {t: v / base[t] for t, v in sides[kernel].items() if t in base}
            print("%s vs %s: table: %s" % (kernel, linux, summary([r for t, r in ratio.items() if t in listed])))
            print("%s vs %s: all:   %s" % (kernel, linux, summary(list(ratio.values()))))
    base = sides.get("linux-off", {})
    if not base or not kernels:
        return 1
    print("\n%-28s %13s %s" % ("test (ns, linux-off)", "linux", " ".join("%20s" % k for k in kernels)))
    order = sorted(base, key=lambda t: -sides[kernels[-1]].get(t, 0) / base[t])
    for test in order:
        cells = [sides[k].get(test) for k in kernels]
        print("%-28s %13.0f %s" % (test, base[test], " ".join("%12.0f %6.2fx" % (c, c / base[test]) if c else "%20s" % "-" for c in cells)))
    return 0


sys.exit(main())
