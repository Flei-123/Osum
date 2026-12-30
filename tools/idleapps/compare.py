#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Watts and CPU per program between two read-only snapshots of an OrientOS device.

On the device (or over the device shell), a minute or more apart:
    /bin/cat /proc/uptime /proc/battery /proc/thermal ; /bin/ps   > first, second
Then: compare.py first second [before-first before-second]
With four files the two intervals are printed side by side (before, after).
"""
import re
import sys

TICKS_PER_SECOND = 100
SHOWN = ("taskbar", "desktop", "starter", "deskicons", "wayd", "firefox", "jarvisd", "-")
PS_ROW = re.compile(r"^\s*(\d+)\s+\d+\s+\w+\s+(\w+)\s+\d+\s+(\d+)\s+\S+\s+(.+?)\s*$")


def parse(path):
    text = open(path, errors="replace").read()
    uptime = float(re.search(r"^(\d+\.\d+) \d+\.\d+$", text, re.M).group(1))
    rate = re.search(r"\brate=(\d+)", text)
    package = re.search(r"\bpkg_mw=(\d+)", text)
    ticks = {}
    for line in text.splitlines():
        row = PS_ROW.match(line)
        if row and row.group(2) != "idle":
            pid, kind, used, name = row.groups()
            ticks[int(pid)] = (kind, name, int(used))
    return {
        "uptime": uptime,
        "battery_w": int(rate.group(1)) / 1000 if rate else None,
        "package_w": int(package.group(1)) / 1000 if package else None,
        "ticks": ticks,
    }


def interval(first, second):
    """Percent of ONE core per program name, plus the mean of both power readings."""
    seconds = second["uptime"] - first["uptime"]
    if seconds <= 0:
        raise ValueError("the second snapshot must be later than the first (no reboot between)")
    cpu = {}
    for pid, (_, name, used) in second["ticks"].items():
        before = first["ticks"].get(pid)
        if before and before[1] == name:
            cpu[name] = cpu.get(name, 0) + 100 * (used - before[2]) / TICKS_PER_SECOND / seconds
    power = {}
    for key in ("battery_w", "package_w"):
        values = [s[key] for s in (first, second) if s[key] is not None]
        power[key] = sum(values) / len(values) if values else None
    return seconds, power, cpu


def report(intervals):
    def row(label, values):
        print("%-22s" % label + "".join("%12s" % ("-" if v is None else "%.1f" % v) for v in values))

    print("%-22s" % "" + "".join("%12s" % n for n in ("before", "after")[-len(intervals):]))
    row("seconds", [i[0] for i in intervals])
    row("battery W", [i[1]["battery_w"] for i in intervals])
    row("package W", [i[1]["package_w"] for i in intervals])
    for name in SHOWN:
        label = "kernel tasks" if name == "-" else name
        row(label + " % core", [i[2].get(name, 0.0) for i in intervals])


def main(paths):
    if len(paths) not in (2, 4):
        sys.exit(__doc__)
    after = interval(parse(paths[0]), parse(paths[1]))
    before = [interval(parse(paths[2]), parse(paths[3]))] if len(paths) == 4 else []
    report(before + [after])


if __name__ == "__main__":
    main(sys.argv[1:])
