#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Report lowercase variables that a `set -u` script reads but never assigns.

Such a read tends to sit in a failure branch (a half-done rename), so the script
dies exactly when the gate has something to report.
Usage: unbound.py <directory>; exit 1 if anything is found.
"""
import pathlib
import re
import sys

NOUNSET = re.compile(r"^\s*set\s+-[a-z]*u", re.M)
QUOTED_HEREDOC = re.compile(r"<<-?\s*(['\"])(\w+)\1[^\n]*\n.*?^\s*\2$", re.S | re.M)
SOURCED = re.compile(r"^\s*(?:\.|source)\s+\"?([^\s\";]+\.sh)", re.M)
REFERENCE = re.compile(r"(?<!\\)\$(?:\{[#!]?)?([a-z_]\w*)([:\-?+=]?)")
ASSIGNMENTS = [
    re.compile(r"(?<![\w$])([a-z_]\w*)(?:\[[^\]]*\])?\+?="),
    re.compile(r"\bfor\s+([a-z_]\w*)\b"),
    re.compile(r"\bfor\s*\(\(\s*([a-z_]\w*)\s*="),
    re.compile(r"\bprintf\s+-v\s+([a-z_]\w*)"),
]
DECLARATION = re.compile(
    r"\b(?:local|declare|readonly|export|read|mapfile|readarray)\b"
    r"((?:[ \t]+(?:-\w+|[a-z_]\w*(?:=(?:\"[^\"]*\"|\S)*)?))+)")
# These need the quoted text: `"${x:=default}"`, and the option string of getopts.
QUOTED_ASSIGNMENTS = [
    re.compile(r"\$\{([a-z_]\w*):?="),
    re.compile(r"\bgetopts\s+(?:\S+[ \t]+)?([a-z_]\w*)"),
]
# `eval "${prefix}_suffix=..."` creates names that are not spelled out anywhere.
EVAL_SUFFIX = re.compile(r"\beval\s+\"\$\{?\w+\}?(_\w+)=")


def split_views(text):
    """Return (expanding, bare): the code that expands variables, and the same
    code with double-quoted text blanked, so that a message such as "x=$x" does
    not pass for an assignment of x.
    """
    text = QUOTED_HEREDOC.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    expanding = []
    bare = []
    double = False
    i = 0
    while i < len(text):
        c = text[i]
        if c == "\\":
            expanding.append(text[i:i + 2])
            bare.append("\n" if text[i + 1:i + 2] == "\n" else "")
            i += 2
            continue
        if c == '"':
            double = not double
        elif c == "'" and not double:
            end = text.find("'", i + 1)
            end = len(text) if end < 0 else end
            lines = "\n" * text.count("\n", i, end)
            expanding.append(lines)
            bare.append(lines)
            i = end + 1
            continue
        elif c == "#" and not double and (i == 0 or text[i - 1] in " \t\n;("):
            end = text.find("\n", i)
            i = len(text) if end < 0 else end
            continue
        expanding.append(c)
        bare.append(c if not double or c in '"\n' else " ")
        i += 1
    return "".join(expanding), "".join(bare)


def assigned(bare):
    names = set()
    for pattern in ASSIGNMENTS:
        names.update(pattern.findall(bare))
    for group in DECLARATION.findall(bare):
        names.update(w.split("=")[0] for w in group.split() if not w.startswith("-"))
    return names


def findings(root):
    scripts = {p: split_views(p.read_text(errors="replace"))
               for p in sorted(root.rglob("*.sh")) if p.is_file() and ".git" not in p.parts}
    by_name = {}
    for path, (_, bare) in scripts.items():
        by_name.setdefault(path.name, []).append(bare)
    for path, (code, bare) in scripts.items():
        if not NOUNSET.search(bare):
            continue
        known = assigned(bare)
        for pattern in QUOTED_ASSIGNMENTS:
            known.update(pattern.findall(code))
        for source in SOURCED.findall(code):
            for other in by_name.get(source.rsplit("/", 1)[-1], []):
                known |= assigned(other)
        suffixes = tuple(EVAL_SUFFIX.findall(code))
        for number, line in enumerate(code.split("\n"), 1):
            for name, operator in REFERENCE.findall(line):
                # `${x:-...}` and friends handle the unset case themselves.
                if name in known or operator in (":", "-", "+", "="):
                    continue
                if suffixes and name.endswith(suffixes):
                    continue
                yield f"{path}:{number}: ${name} is read but never assigned"


def main():
    found = list(findings(pathlib.Path(sys.argv[1])))
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
