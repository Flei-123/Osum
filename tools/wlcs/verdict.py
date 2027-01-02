#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judge a serial log of the wlcs gate against the expected non-passing cases.

  verdict.py <serial log> <expected.tsv> [--report <result.tsv>]

The last line printed is "<ok> <bad>". A case is bad when it fails without being listed as red, or when the run
did not finish. expected.tsv: <test name or prefix*> TAB red|na TAB reason.
"""
import argparse
import collections
import fnmatch
import re

RESULT = re.compile(r"^WLCS (PASS|FAIL|SKIP) (\d+) (\S+)")


def load_expected(path):
    rules = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if line.strip() and not line.startswith("#"):
                pattern, state, reason = line.rstrip("\n").split("\t", 2)
                rules.append((pattern, state, reason))
    return rules


def expected_state(rules, name):
    # Only * is a wildcard: parameterised names contain [ ] and ?.
    for pattern, state, _ in rules:
        if name == pattern or ("*" in pattern and fnmatch.fnmatchcase(name, pattern.replace("[", "[[]"))):
            return state
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("serial")
    parser.add_argument("expected")
    parser.add_argument("--report")
    args = parser.parse_args()
    rules = load_expected(args.expected)
    total, results = None, {}
    with open(args.serial, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            match = RESULT.match(line)
            if match:
                results[match.group(3)] = match.group(1)
            elif line.startswith("WLCS-TOTAL "):
                total = int(line.split()[1])
    counts = collections.Counter()
    bad = []
    rows = []
    for name, verdict in results.items():
        state = expected_state(rules, name)
        kind = "na" if verdict == "SKIP" or state == "na" else {"PASS": "green", "FAIL": "red"}[verdict]
        counts[kind] += 1
        rows.append("%s\t%s\n" % (name, kind))
        if kind == "red" and state != "red":
            bad.append(name)
    if total is None or len(results) < total:
        bad.append("run incomplete: %d of %s cases reported" % (len(results), total))
    if args.report:
        with open(args.report, "w", encoding="utf-8") as handle:
            handle.writelines(sorted(rows))
    for name in bad:
        print("  FAIL  %s" % name)
    print("WLCS: %d green, %d red, %d not applicable" % (counts["green"], counts["red"], counts["na"]))
    print("%d %d" % (counts["green"], len(bad)))


if __name__ == "__main__":
    main()
