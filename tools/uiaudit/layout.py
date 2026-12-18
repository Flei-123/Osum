#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Static layout audit: a plain `fuiscene.row` centres its children, so a list/table next to another block of a
# different height makes the shorter one jump by half the difference. Such "sidebar + content" rows must be
# built with `fuiscene.split` (children pinned to the top edge).
#   python3 -I tools/uiaudit/layout.py <repo-root>      exit 1 when a finding exists
import glob
import re
import sys

ROOT = sys.argv[1]
TABLES = ("table_list", "table_blob")
BLOCKS = TABLES + ("column", "editor", "memo", "image", "canvas", "canvas2", "card", "pane_open", "scroll_root")
ROW_DEF = re.compile(r"(?:let|var)\s+(\w+)\s*:\s*usize\s*=\s*fuiscene\.row\(")
CHILD = re.compile(r"fuiscene\.(\w+)\(\s*(\w+)\s*[,)]")


def scan_file(path):
    findings = []
    rows = {}

    def flush():
        for var, (line, kids) in rows.items():
            if len(kids) >= 2 and any(k in TABLES for k in kids):
                findings.append((path, line, "row `%s` mixes %s: use fuiscene.split" % (var, ",".join(kids))))
        rows.clear()

    with open(path, encoding="utf-8", errors="replace") as f:
        for no, text in enumerate(f, 1):
            if text.startswith("fn "):
                flush()
            m = ROW_DEF.search(text)
            if m:
                rows[m.group(1)] = (no, [])
            m = CHILD.search(text)
            if m and m.group(2) in rows and m.group(1) in BLOCKS:
                rows[m.group(2)][1].append(m.group(1))
    flush()
    return findings


def main():
    findings = []
    for path in sorted(glob.glob(ROOT + "/kernel/user/**/*.fi", recursive=True)):
        findings += scan_file(path)
    for path, line, msg in findings:
        print("FINDING %s:%d %s" % (path[len(ROOT) + 1:], line, msg))
    print("%d finding(s)" % len(findings))
    return 1 if findings else 0


sys.exit(main())
