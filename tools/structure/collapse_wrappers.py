#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Collapse the 3-line wrappers that split_apply --wrap writes into one line each.

usage: collapse_wrappers.py FILE...

Only exact `fn f(..) [-> T] {\n    [return ]mod.f(..)\n}` blocks are touched; blank lines
between two collapsed wrappers (or wrapper and const alias) are dropped.
"""
import re
import sys

WRAPPER = re.compile(
    r"^fn (\w+)\(([^\n]*)\)((?: -> [^\n{]+)?) \{\n    ((?:return )?\w+\.\w+\([^\n]*\))\n\}\n", re.M)
ONE_LINER = re.compile(r"^(?:fn \w+\(.*\{ .* \}|const \w+: \w+ = \w+\.\w+)$")


def collapse(text):
    text = WRAPPER.sub(lambda m: "fn %s(%s)%s { %s }\n" % m.groups(), text)
    lines, out = text.split("\n"), []
    for i, line in enumerate(lines):
        before, after = (out[-1] if out else ""), (lines[i + 1] if i + 1 < len(lines) else "")
        if line == "" and ONE_LINER.match(before) and ONE_LINER.match(after):
            continue
        out.append(line)
    return "\n".join(out)


for path in sys.argv[1:]:
    src = open(path, encoding="latin-1", newline="").read()
    open(path, "w", encoding="latin-1", newline="").write(collapse(src))
