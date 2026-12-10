#!/usr/bin/env python3
"""Unify ratchet: counts code that bypasses the one central system (rows in areas.py).

  count.py              table of all metrics
  count.py --json       values as JSON
  count.py --check      exit 1 if a metric grew above baseline.json (shrinking is reported STALE)
  count.py --update     lower baseline.json to the current values (never raises)
  count.py --selftest   every row's planted sample is counted, a clean file is not
"""

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from areas import METRICS  # noqa: E402

BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "baseline.json")
CLEAN_TEXT = "fn clean(a: u64) -> u64 {\n    return a\n}\n"


def tracked_files(root):
    out = subprocess.run(["git", "ls-files"], cwd=root, capture_output=True, check=True).stdout
    return out.decode("utf-8", "replace").splitlines()


def select(files, metric):
    picked = [f for f in files if any(fnmatch.fnmatch(f, p) for p in metric.paths)]
    return [f for f in picked if not any(fnmatch.fnmatch(f, p) for p in metric.exclude)]


def read_text(root, rel):
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        return ""
    # Some sources carry NUL bytes (hidin, ksym, bootargs); latin-1 never fails.
    with open(path, encoding="latin-1") as handle:
        return handle.read()


def measure(root, metric, files):
    chosen = select(files, metric)
    if metric.kind == "files":
        return len(chosen)
    texts = (read_text(root, f) for f in chosen)
    if metric.kind == "lines":
        return sum(t.count("\n") for t in texts)
    pattern = re.compile(metric.pattern, re.M)
    if metric.kind == "matches":
        return sum(len(pattern.findall(t)) for t in texts)
    if metric.kind == "matching_files":
        absent = re.compile(metric.absent, re.M) if metric.absent else None
        return sum(1 for t in texts if pattern.search(t) and not (absent and absent.search(t)))
    raise ValueError(f"unknown kind {metric.kind} in {metric.key}")


def collect(root):
    files = tracked_files(root)
    return {m.key: measure(root, m, files) for m in METRICS}


def compare(values, baseline):
    problems = []
    for key, value in sorted(values.items()):
        limit = baseline.get(key)
        if limit is None:
            problems.append(f"FAIL {key}: no baseline (run count.py --update once)")
        elif value > limit:
            problems.append(f"FAIL {key}: {value} > baseline {limit} (may only shrink; use fUi/the central lib)")
        elif value < limit:
            print(f"STALE {key}: {value} < baseline {limit}, run count.py --update")
        else:
            print(f"OK   {key} = {value}")
    return problems


def write_baseline(values):
    if os.path.exists(BASELINE):
        old = json.load(open(BASELINE, encoding="utf-8"))
        grown = [k for k, v in values.items() if k in old and v > old[k]]
        if grown:
            sys.exit(f"unify: refusing to raise {', '.join(sorted(grown))}")
    with open(BASELINE, "w", encoding="utf-8") as handle:
        json.dump(values, handle, indent=1, sort_keys=True)
        handle.write("\n")


def selftest_metric(metric, work):
    rel, text = metric.sample
    path = os.path.join(work, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    planted = measure(work, metric, [rel])
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(CLEAN_TEXT)
    clean = measure(work, metric, [rel])
    os.remove(path)
    if metric.kind in ("files", "lines"):
        return planted >= 1
    return planted >= 1 and clean == 0


def selftest():
    failed = 0
    with tempfile.TemporaryDirectory() as work:
        for metric in METRICS:
            good = selftest_metric(metric, work)
            failed += 0 if good else 1
            print(f"{'OK  ' if good else 'FAIL'} counter-proof {metric.key}: planted sample counted")
    return failed


def print_table(values):
    for m in METRICS:
        print(f"{m.area:13} {m.key:26} {values[m.key]:>7}  {m.doc}")


def main():
    parser = argparse.ArgumentParser(description="unify ratchet: code outside the central system may only shrink")
    parser.add_argument("--root", default=".")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--json", action="store_true")
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--update", action="store_true")
    mode.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        sys.exit(1 if selftest() else 0)
    values = collect(args.root)
    if args.json:
        print(json.dumps(values, indent=1, sort_keys=True))
    elif args.update:
        write_baseline(values)
    elif args.check:
        problems = compare(values, json.load(open(BASELINE, encoding="utf-8")))
        for line in problems:
            print(line)
        sys.exit(1 if problems else 0)
    else:
        print_table(values)


if __name__ == "__main__":
    main()
