# SPDX-License-Identifier: GPL-2.0-only
"""Unsafe ratchet: asm blocks, raw pointer sites and core lines may only shrink."""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import count  # noqa: E402

BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "baseline.json")
FIELDS = ("asm", "raw")


def compare(current, baseline):
    """Return (failures, shrunk) lists of messages."""
    failures, shrunk = [], []
    for key, limit in sorted(baseline["totals"].items()):
        value = current["totals"][key]
        if value > limit:
            failures.append(f"FAIL total {key}: {value} > baseline {limit}")
        elif value < limit:
            shrunk.append(f"total {key}: {value} < baseline {limit}")
    for rel, now in sorted(current["files"].items()):
        was = baseline["files"].get(rel, {"asm": 0, "raw": 0})
        for field in FIELDS:
            if now[field] > was[field]:
                failures.append(f"FAIL {rel}: {field} {now[field]} > baseline {was[field]}")
    return failures, shrunk


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".")
    parser.add_argument("--baseline", default=BASELINE)
    parser.add_argument("--update", action="store_true", help="write the current (lower) values as baseline")
    args = parser.parse_args()
    current = count.collect(args.root)
    totals = current["totals"]
    print(f"asm_blocks={totals['asm_blocks']} raw_pointer_sites={totals['raw_pointer_sites']} "
          f"core_lines={totals['core_lines']} (target <= {count.CORE_LINE_TARGET})")
    with open(args.baseline, encoding="utf-8") as handle:
        baseline = json.load(handle)
    failures, shrunk = compare(current, baseline)
    if failures:
        print("\n".join(failures))
        sys.exit(1)
    if args.update:
        with open(args.baseline, "w", encoding="utf-8") as handle:
            json.dump(current, handle, indent=0, sort_keys=True)
            handle.write("\n")
        print("baseline updated")
    elif shrunk:
        print("\n".join(f"SHRUNK {m}" for m in shrunk))
        print("unsafe numbers fell: run `python3 tools/unsafecount/ratchet.py --update` and commit baseline.json")


if __name__ == "__main__":
    main()
