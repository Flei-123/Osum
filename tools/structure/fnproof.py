#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prove a pure-move split without a disassembly: every fn/static/const of the
old file (from git) must appear byte-identical in the new files once module
qualifiers are stripped.

usage: fnproof.py OLD_REF:PATH NEW_FILE...
"""
import re
import subprocess
import sys

DECL = re.compile(r"^(fn|static mut|const)\s+([A-Za-z_]\w*)")


def split_items(text):
    """name -> source text of each top-level item (brace/paren balanced)."""
    items, lines, i = {}, text.split("\n"), 0
    while i < len(lines):
        m = DECL.match(lines[i])
        if not m:
            i += 1
            continue
        depth, j = 0, i
        while True:
            code = lines[j].split("//")[0]
            depth += code.count("{") + code.count("[") + code.count("(")
            depth -= code.count("}") + code.count("]") + code.count(")")
            if depth <= 0 and (m.group(1) != "fn" or "{" in "".join(lines[i:j + 1])):
                break
            j += 1
        items[m.group(2)] = "\n".join(lines[i:j + 1])
        i = j + 1
    return items


def module_stems():
    """Every module name in the tree: qualifiers differ after any split, so all are stripped."""
    now = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard", "*.fi"],
                         capture_output=True, text=True, check=True).stdout.split()
    before = subprocess.run(["git", "ls-tree", "-r", "--name-only", "HEAD"],
                            capture_output=True, text=True, check=True).stdout.split()
    return {f.rsplit("/", 1)[-1][:-3] for f in now + before if f.endswith(".fi")}


def normalize(text, mods):
    pattern = r"(?<![\w.])(?:%s)\." % "|".join(sorted(map(re.escape, mods), key=len, reverse=True))
    return re.sub(r"\s+", " ", re.sub(pattern, "", text))


def main():
    ref, new_files = sys.argv[1], sys.argv[2:]
    old_text = subprocess.run(["git", "show", ref], capture_output=True, check=True).stdout.decode("latin-1")
    mods = module_stems() | {ref.rsplit("/", 1)[-1][:-3]}
    old = {k: normalize(v, mods) for k, v in split_items(old_text).items()}
    new = {}
    for f in new_files:
        for k, v in split_items(open(f, encoding="latin-1").read()).items():
            new[k] = normalize(v, mods)
    missing = sorted(set(old) - set(new))
    extra = sorted(set(new) - set(old))
    diff = sorted(k for k in old if k in new and old[k] != new[k])
    print("items old=%d new=%d missing=%s extra=%s different=%s" % (len(old), len(new), missing, extra, diff))
    return 1 if missing or extra or diff else 0


if __name__ == "__main__":
    sys.exit(main())
