#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Longest pause between the guest's polls, read from the /proc/uptime line that follows each ==POLL== marker."""
import re
import sys


def main():
    path, limit = sys.argv[1], float(sys.argv[2])
    stamps = []
    wanted = False
    with open(path, encoding="ascii", errors="replace") as handle:
        for line in handle:
            if line.startswith("==POLL=="):
                wanted = True
            elif wanted:
                found = re.match(r"(\d+(?:\.\d+)?)\s", line)
                if found:
                    stamps.append(float(found.group(1)))
                    wanted = False
    if len(stamps) < 3:
        print("only %d polls seen" % len(stamps))
        return 1
    gap = max(b - a for a, b in zip(stamps, stamps[1:]))
    print("longest pause between polls %.1f s over %d polls (limit %.0f s)" % (gap, len(stamps), limit))
    return 0 if gap <= limit else 1


if __name__ == "__main__":
    sys.exit(main())
