#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Summarize gateprof.py results: states, guests and their lifetimes, fixed host sleeps, compilers."""
import collections
import json
import os
import sys


def summarize(path):
    with open(path) as f:
        data = json.load(f)
    total = data["total"] or 1
    print(f"== {os.path.basename(path)[:-5]} rc={data['rc']} total={data['total']}s load={data['load']:.0f}")
    print("  states: " + ", ".join(f"{k} {100 * v / total:.0f}%" for k, v in data["states"].items()))
    groups = collections.defaultdict(list)
    for proc in data["processes"]:
        life = proc.get("last", proc["first"]) - proc["first"]
        if proc["name"].startswith("qemu-system"):
            groups["guests"].append((life, proc["cpu"]))
        elif proc["name"].startswith("firnc"):
            groups["compilers"].append((life, proc["cpu"]))
        elif proc["name"] == "sleep":
            groups["host sleeps"].append((life, proc["cpu"]))
    for name, items in groups.items():
        wall = sum(life for life, _ in items)
        cpu = sum(used for _, used in items)
        print(f"  {name}: {len(items)}, {wall:.0f}s summed, {cpu:.0f} cpu s, longest {max(items)[0]:.0f}s")


def main():
    for path in sys.argv[1:]:
        summarize(path)


if __name__ == "__main__":
    main()
