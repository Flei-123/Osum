#!/usr/bin/env python3
"""Median and spread of the cold/warm start times and disk requests per system."""
import json
import pathlib
import re
import statistics
import sys

MARK = re.compile(r"COLD (\w+) (begin|png|exit)\b.*? t=([0-9.]+)")


def read_run(directory):
    serial = directory / "ser.txt"
    disk = directory / "disk.json"
    if not serial.exists() or not disk.exists():
        return None
    times = {f"{run} {kind}": float(t) for run, kind, t in MARK.findall(serial.read_text(errors="replace"))}
    stats = json.loads(disk.read_text())
    if not all(key in times and key in stats for key in ("cold begin", "cold png")):
        return None
    result = {}
    for run in ("cold", "warm"):
        begin, png = f"{run} begin", f"{run} png"
        if begin in times and png in times and png in stats:
            operations = stats[png]["rd_operations"] - stats[begin]["rd_operations"]
            size = stats[png]["rd_bytes"] - stats[begin]["rd_bytes"]
            result[f"{run} s"] = times[png] - times[begin]
            result[f"{run} reads"] = operations
            result[f"{run} MiB"] = size / 2**20
            result[f"{run} KiB/read"] = size / 1024 / operations if operations else 0.0
    result["load"] = stats["cold begin"]["load"]
    return result


def describe(values):
    return "median %8.2f  min %8.2f  max %8.2f  n=%d" % (
        statistics.median(values), min(values), max(values), len(values))


def main():
    for system in sorted(pathlib.Path(sys.argv[1]).iterdir()):
        runs = [r for r in (read_run(d) for d in sorted(system.iterdir())) if r]
        if not runs:
            print(system.name, "no complete run")
            continue
        print(system.name)
        for key in runs[0]:
            print("  %-14s %s" % (key, describe([r[key] for r in runs if key in r])))


if __name__ == "__main__":
    main()
