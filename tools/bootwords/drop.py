#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Remove boot words from one registry file kernel/lib/modes/words_<group>.fi.

  drop.py kernel/lib/modes/words_wm.fi vgpuuhr vgpuereig

Deletes the M_* constants, their export entries and the matching entries of the four parallel tables
(names, docs, bits, meta), then fixes COUNT and the array lengths. It does NOT touch the readers
(kstate.mode_on calls) or hand-written parse code: delete those first, build, then regenerate
docs/bootwords.md with tools/bootwords/gen.py and prove the build with tools/structure/disdiff.py.
"""
import re
import sys

STRING_TABLES = ("names", "docs")


def string_table(text, name):
    """The `static mut <name>: [u8; N] = "a\\0b\\0"` declaration and its entries."""
    match = re.search(r'static mut %s: \[u8; \d+\] = "((?:[^"\\]|\\.)*)"' % name, text)
    return match, match.group(1).split("\\0")[:-1]


def table_bytes(entries):
    # Firn array length = string length with every \0 escape counted as one byte
    return sum(len(entry) + 1 for entry in entries)


def rewrite_string_table(text, name, keep):
    match, entries = string_table(text, name)
    kept = [entries[i] for i in keep]
    body = "".join(entry + "\\0" for entry in kept)
    declaration = 'static mut %s: [u8; %d] = "%s"' % (name, table_bytes(kept), body)
    return text.replace(match.group(0), declaration)


def rewrite_list_table(text, name, element, keep):
    match = re.search(r"static mut %s: \[u64; \d+\] = \[(.*?)\]\n" % name, text, re.S)
    entries = re.split(r", (?=%s)" % re.escape(element), match.group(1).strip())
    declaration = "static mut %s: [u64; %d] = [%s]\n" % (name, len(keep), ", ".join(entries[i] for i in keep))
    return text.replace(match.group(0), declaration), entries


def drop_words(text, words):
    _, names = string_table(text, "names")
    _, docs = string_table(text, "docs")
    drop = [i for i, name in enumerate(names) if name in words]
    if len(drop) != len(words):
        sys.exit("word not in the registry: %s" % ", ".join(sorted(words - {names[i] for i in drop})))
    keep = [i for i in range(len(names)) if i not in drop]
    text, bits = rewrite_list_table(text, "bits", "M_", keep)
    text, meta = rewrite_list_table(text, "meta", "kind.", keep)
    if not len(names) == len(docs) == len(bits) == len(meta):
        sys.exit("tables differ in length: names %d docs %d bits %d meta %d" % (len(names), len(docs), len(bits), len(meta)))
    for name in STRING_TABLES:
        text = rewrite_string_table(text, name, keep)
    text = re.sub(r"const COUNT: u64 = \d+", "const COUNT: u64 = %d" % len(keep), text)
    for index in drop:
        constant = bits[index]
        text, removed = re.subn(r"^const %s: u64 = \d+[^\n]*\n" % re.escape(constant), "", text, flags=re.M)
        text, exported = re.subn(r"(export \{[^}]*?), %s\b" % re.escape(constant), r"\1", text)
        if removed != 1 or exported != 1:
            sys.exit("constant %s: %d definitions, %d export entries" % (constant, removed, exported))
    return text


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    path, words = sys.argv[1], set(sys.argv[2:])
    # the registry files are latin-1 in places; keep every byte as it is
    with open(path, encoding="latin-1") as handle:
        text = handle.read()
    with open(path, "w", encoding="latin-1", newline="") as handle:
        handle.write(drop_words(text, words))
    print("dropped %s from %s" % (", ".join(sorted(words)), path))


if __name__ == "__main__":
    main()
