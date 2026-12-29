#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import argparse
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check import GERMAN_WORDS, UMLAUT, catalog, is_exempt, is_key, literals  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "baseline.json")
UI_IMPORT = re.compile(r"^import (fuiscene|fuiapp|uikit)\b", re.M)
ENGLISH = re.compile(r"^[A-Z][a-z]{2,}")
METRICS = ("german", "english", "missing")


def ui_programs():
    programs = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "kernel/user/*.fi"))):
        text = open(path, encoding="utf-8", errors="replace").read()
        if not UI_IMPORT.search(text):
            continue
        name = os.path.basename(path)[:-3]
        parts = sorted(glob.glob(os.path.join(ROOT, "kernel/user", name, "*.fi")))
        programs[name] = [path] + parts
    return programs


def classify(literal, prefixes, en, de):
    # A key table packs several keys into one literal, separated by \0.
    parts = [p for p in literal.split("\\0") if p]
    if parts and all(is_key(p) for p in parts):
        absent = any(p.split(".", 1)[0] in prefixes and (p not in en or p not in de) for p in parts)
        return "missing" if absent else None
    plain = literal.replace("\\0", "").strip()
    if is_exempt(literal):
        return None
    if UMLAUT.search(plain) or any(w in plain for w in GERMAN_WORDS):
        return "german"
    if ENGLISH.match(plain):
        return "english"
    return None


def count_program(files, prefixes, en, de):
    counts = dict.fromkeys(METRICS, 0)
    for path in files:
        for line in open(path, encoding="utf-8", errors="replace"):
            for lit in literals(line):
                kind = classify(lit, prefixes, en, de)
                if kind:
                    counts[kind] += 1
    return counts


def measure():
    en, de = set(catalog("en")), set(catalog("de"))
    prefixes = {k.split(".", 1)[0] for k in en | de if "." in k}
    table = {name: count_program(files, prefixes, en, de) for name, files in ui_programs().items()}
    totals = {m: sum(c[m] for c in table.values()) for m in METRICS}
    return table, totals


def print_table(table, totals, top):
    ranked = sorted(table.items(), key=lambda kv: -(kv[1]["german"] + kv[1]["english"]))
    print("%-16s %7s %7s %7s" % ("program", *METRICS))
    for name, c in ranked[:top]:
        print("%-16s %7d %7d %7d" % (name, c["german"], c["english"], c["missing"]))
    print("i18n-scan: programs=%d german=%d english=%d missing=%d"
          % (len(table), totals["german"], totals["english"], totals["missing"]))


def ratchet(totals, baseline):
    base = json.load(open(baseline, encoding="utf-8"))
    worse = [m for m in METRICS if totals[m] > base[m]]
    for m in worse:
        print("i18n-scan: %s rose %d -> %d (hard-coded UI strings may only drop)" % (m, base[m], totals[m]))
    return 1 if worse else 0


def main():
    ap = argparse.ArgumentParser(description="count hard-coded UI strings per program (read-only)")
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--ratchet", action="store_true", help="fail if a total is above baseline.json")
    ap.add_argument("--update", action="store_true", help="write the current totals to baseline.json")
    ap.add_argument("--baseline", default=BASELINE)
    args = ap.parse_args()
    args.baseline = os.path.abspath(args.baseline)
    os.chdir(ROOT)
    table, totals = measure()
    print_table(table, totals, args.top)
    if args.update:
        with open(args.baseline, "w", encoding="utf-8") as f:
            json.dump(totals, f, indent=2, sort_keys=True)
            f.write("\n")
        return 0
    return ratchet(totals, args.baseline) if args.ratchet else 0


if __name__ == "__main__":
    sys.exit(main())
