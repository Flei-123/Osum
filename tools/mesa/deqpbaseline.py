#!/usr/bin/env python3
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deqpcheck

COMPLETE_PERCENT = 95
CUT_PERCENT = 75


def floor_for(group):
    percent = CUT_PERCENT if group["cut"] or group["rc"] == deqpcheck.TIMEOUT_RC else COMPLETE_PERCENT
    return group["pass"] * percent // 100


def merge(existing, groups):
    merged = dict(existing)
    for name, group in groups.items():
        if group["pass"] > 0:
            merged[name] = max(merged.get(name, 0), floor_for(group))
    return merged


def main():
    groups, _ = deqpcheck.parse(sys.argv[1])
    existing = deqpcheck.load_baseline(sys.argv[2])
    for name, floor in sorted(merge(existing, groups).items()):
        print("%s %d" % (name, floor))


if __name__ == "__main__":
    main()
