#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static ratchet for the battery time path (see tools/battest/README.md).

Findings (exit 1 when any):
  - a second place computes a battery time (remaining * 60 / rate) outside lib/power/battest.fi
  - a battery source does not feed the estimator (ACPI read_bst, SAM state, static tables)
  - a source does not raise the change event / the SAM event path is not wired
usage: check.py <repo root>
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
ESTIMATOR = "lib/power/battest.fi"
# `<x> * 60 / <...rate...>`: capacity per hour -> minutes, the shape of every hand-rolled battery time
HAND_ROLLED = re.compile(r"\*\s*(60|MINUTES_PER_HOUR)\s*\)?\s*/\s*\(?\*?\w*\.?\w*(rate|ema)\b", re.I)

# (file, required text, what it protects)
WIRING = [
    ("kernel/pwr/batt.fi", "battest.minutes(est(state))", "batt.minutes reads the estimator"),
    ("kernel/pwr/batt.fi", "fn feed_estimate", "one feeding entry for all sources"),
    ("kernel/acpi/acpiev.fi", "batt.feed_estimate(state, zust", "ACPI _BST read feeds the estimator"),
    ("kernel/pwr/batt.fi", "feed_estimate(state, bst_state, rate, remain", "SAM state feeds the estimator"),
    ("kernel/pwr/batt.fi", "feed_estimate(state, g(state, BT_STATE)", "static table refresh feeds the estimator"),
    ("kernel/drv/hid/sam/sambat.fi", "acpiev.mark(state, acpiev.EV_BATT)", "SAM battery change raises EV_BATT"),
    ("kernel/drv/hid/sam/sambat.fi", "acpiev.mark(state, acpiev.EV_AC)", "SAM mains change raises EV_AC"),
    ("kernel/drv/hid/sam/sam.fi", "sambat.poke()", "SAM TC_BAT event triggers an immediate read"),
    ("kernel/drv/hid/sam/sam.fi", "enable_battery_events(state)", "SAM battery events are enabled at bring-up"),
    ("kernel/pwr/pmon.fi", "kstate.set(state, pm(PM_MINUTES), batt.minutes(state))", "pmon caches the one estimate"),
]


def source_files():
    for base in ("kernel", "lib"):
        for p in (ROOT / base).rglob("*.fi"):
            yield p


def main():
    findings = []
    for p in source_files():
        rel = p.relative_to(ROOT).as_posix()
        if rel == ESTIMATOR:
            continue
        text = p.read_text(encoding="latin-1")
        for n, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            if HAND_ROLLED.search(line):
                findings.append(f"{rel}:{n}: hand-rolled battery time: {line.strip()}")
    for rel, needle, what in WIRING:
        f = ROOT / rel
        text = f.read_text(encoding="latin-1") if f.exists() else ""
        if needle not in text:
            findings.append(f"{rel}: missing `{needle}` ({what})")
    for item in findings:
        print("FINDING", item)
    print(f"battest check: {len(findings)} finding(s)")
    return 1 if findings else 0


sys.exit(main())
