#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prints the settings-area table of docs/SYSTEM-EXTENSIONS.md from etc/settings.schema.

usage: areas.py <schema> [<doc>]   -- with <doc>: exit 1 when the table between the AREAS markers differs (drift guard)
"""
import sys

START, END = "<!-- AREAS:START -->", "<!-- AREAS:END -->"


def table(schema_path):
    areas = {}
    with open(schema_path) as f:
        for line in f:
            if not line.startswith("setting "):
                continue
            fields = line.split()
            area = fields[1].split(".")[0]
            critical = "critical" in fields[2:7]
            row = areas.setdefault(area, [0, 0])
            row[1 if critical else 0] += 1
    out = ["| area | keys an app may be granted | critical keys (never grantable) |", "|---|---|---|"]
    for area in sorted(areas):
        out.append("| `settings.%s.*` | %d | %d |" % (area, areas[area][0], areas[area][1]))
    return "\n".join(out)


def main():
    text = table(sys.argv[1])
    if len(sys.argv) < 3:
        print(text)
        return 0
    doc = open(sys.argv[2]).read()
    if START not in doc or END not in doc:
        print("markers missing in", sys.argv[2])
        return 1
    have = doc.split(START, 1)[1].split(END, 1)[0].strip()
    if have != text:
        print("settings area table in %s is stale; regenerate with areas.py" % sys.argv[2])
        return 1
    return 0


sys.exit(main())
