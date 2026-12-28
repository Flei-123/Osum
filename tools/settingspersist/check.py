#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <seed.conf> <final.conf>

Exit 0 when both switches were saved and shape, dark_scheme and accent equal the seed values."""
import sys

KEPT_KEYS = ("shape", "dark_scheme", "accent")
SAVED = {"taskbar_clear": ("on", "1"), "shadow": ("on", "1")}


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
    problems = ["%s=%s not saved" % (key, final.get(key)) for key, on in SAVED.items() if final.get(key) not in on]
    problems += ["%s %s -> %s" % (key, seed.get(key), final.get(key)) for key in KEPT_KEYS if final.get(key) != seed.get(key)]
    print(" ".join("%s=%s" % (key, final.get(key)) for key in (*SAVED, *KEPT_KEYS)) + (" [%s]" % "; ".join(problems) if problems else ""))
    return 1 if problems else 0


sys.exit(main())
