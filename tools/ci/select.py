#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pick the gates of the quick CI stage from the committed gate inventory (docs/gate-inventory.tsv).

  select.py quick   comma list: pinned guards + smoke gates + host gates that are fast and reliable
  select.py rest    comma list: every other gate with a runner (nightly stage)
  select.py plan    human readable plan incl. profiles without a smoke yet

Host rule: needs `-`/`host`, runner folder never mentions qemu, median wall time <= MAX_MEDIAN_S, pass rate >= MIN_PASS_PCT.
Regenerate the inventory (python3 tools/qa/inventory.py) to let slow or flaky gates drop out and new ones join.
"""
import csv
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
INVENTORY = os.path.join(ROOT, "docs", "gate-inventory.tsv")
STAGES = os.environ.get("CI_STAGES") or os.path.join(ROOT, "tools", "ci", "stages.tsv")
MANIFEST = os.path.join(ROOT, "tools", "qa", "gates.tsv")
HOST_NEEDS = ("-", "host")
MAX_MEDIAN_S = 120
MIN_PASS_PCT = 80


def read_rows(path):
    with open(path, encoding="utf-8") as fh:
        return list(csv.DictReader(fh, delimiter="\t"))


def is_fast_host_gate(row):
    if row["needs"] not in HOST_NEEDS or row["uses_qemu"] != "no" or "dead" in row["flags"]:
        return False
    if row["median_s"] == "" or row["pass_pct"] == "":
        return False
    return int(row["median_s"]) <= MAX_MEDIAN_S and int(row["pass_pct"]) >= MIN_PASS_PCT


def stage_gates(stages, kind):
    return [s["gate"] for s in stages if s["kind"] == kind and s["status"] == "active"]


def quick_set():
    inventory = read_rows(INVENTORY)
    stages = read_rows(STAGES)
    known = {r["gate"] for r in read_rows(MANIFEST)}
    chosen = stage_gates(stages, "pin") + stage_gates(stages, "smoke")
    unknown = [g for g in chosen if g not in known]
    if unknown:
        sys.exit("tools/ci/stages.tsv names gates missing from the manifest: " + ",".join(unknown))
    chosen += [r["gate"] for r in inventory if is_fast_host_gate(r)]
    return list(dict.fromkeys(chosen))


def rest_set():
    quick = set(quick_set())
    runners = {r["gate"] for r in read_rows(MANIFEST)}
    docs = {r["gate"] for r in read_rows(INVENTORY) if "doc-row" in r["flags"]}
    return [g for g in sorted(runners) if g not in quick and g not in docs]


def print_plan():
    stages = read_rows(STAGES)
    quick = quick_set()
    print("quick stage: %d gates" % len(quick))
    for s in stages:
        print("  %-5s %-8s %-14s %s" % (s["kind"], s["name"], s["gate"], s["status"]))
    print("  host gates by rule: %d" % (len(quick) - len(stage_gates(stages, "pin")) - len(stage_gates(stages, "smoke"))))
    print("rest (nightly stage): %d gates" % len(rest_set()))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "plan"
    if mode == "quick":
        print(",".join(quick_set()))
    elif mode == "rest":
        print(",".join(rest_set()))
    elif mode == "plan":
        print_plan()
    else:
        sys.exit("usage: select.py quick|rest|plan")


if __name__ == "__main__":
    main()
