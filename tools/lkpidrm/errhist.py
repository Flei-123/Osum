#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Histogram of the first compiler errors in a firsterr.sh result: the biggest groups are the shim gaps worth fixing first.

Usage: errhist.py <out.tsv> [top-n]
"""
import collections
import re
import sys

DEFAULT_TOP = 30
MESSAGE_WIDTH = 100


def normalize(message):
    # Drop the parts that differ between units of one root cause.
    message = re.sub(r"\s*\(first use in this function\).*", "", message)
    return re.sub(r"; did you mean.*", "", message)[:MESSAGE_WIDTH]


def main():
    path = sys.argv[1]
    top = int(sys.argv[2]) if len(sys.argv) > 2 else DEFAULT_TOP
    counts = collections.Counter()
    example = {}
    compiling = total = 0
    for line in open(path):
        unit, _, error = line.rstrip("\n").partition("\t")
        total += 1
        if not error.strip():
            compiling += 1
            continue
        found = re.search(r"(?:error|fatal error): (.*)", error)
        key = normalize(found.group(1) if found else error)
        counts[key] += 1
        example.setdefault(key, unit.rsplit("/", 1)[-1])
    print("compiling: %d of %d" % (compiling, total))
    for key, n in counts.most_common(top):
        print(n, key, "|", example[key])


if __name__ == "__main__":
    main()
