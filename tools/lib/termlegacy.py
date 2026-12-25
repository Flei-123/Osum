#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

SIZE = re.compile(rb"term: size (\d+)x(\d+)")
CURSOR = re.compile(rb"term: cursor (\d+) \|(\d+)")
ROW = re.compile(rb"term: row (\d+) \|(.*)")


def flush(out, rows):
    for number, text in rows:
        out.append(b"wm: termzeile %s [%s]" % (number, text))
    for number, text in rows:
        out.append(b"wm: tw0 %s [%s]" % (number, text))
    rows.clear()


def witness(lines):
    out = []
    rows = []
    size = (b"0", b"0")
    for line in lines:
        match = ROW.search(line)
        if match:
            out.append(line)
            rows.append(match.groups())
            continue
        flush(out, rows)
        out.append(line)
        match = SIZE.search(line)
        if match:
            size = match.groups()
            continue
        match = CURSOR.search(line)
        if match:
            out.append(b"wm: termwin win=0 tty=0 focus=1 cols=%s rows=%s x=0 y=0 ccx=%s ccy=%s" % (size + match.groups()))
    flush(out, rows)
    return out


def witnessable(raw, lines):
    """Number of leading lines that get witness lines: all, unless the log ends inside the last dump."""
    # Gates quit the guest while the terminal keeps dumping, so the log may end mid-line or mid-dump. Such a dump
    # would look like lost rows.
    whole = len(lines) if raw.endswith(b"\n") else len(lines) - 1
    cursor = None
    wanted = missing = 0
    for index, line in enumerate(lines[:whole]):
        size = SIZE.search(line)
        if size:
            wanted = int(size.group(2))
        elif CURSOR.search(line):
            cursor, missing = index, wanted
        elif ROW.search(line):
            missing -= 1
    return cursor if cursor is not None and missing > 0 else len(lines)


def convert(raw):
    lines = raw.splitlines()
    cut = witnessable(raw, lines)
    return b"\n".join(witness(lines[:cut]) + lines[cut:]) + b"\n"


def main(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    with open(path, "wb") as handle:
        handle.write(convert(raw))


if __name__ == "__main__":
    main(sys.argv[1])
