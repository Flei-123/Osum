#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

SIZE = re.compile(rb"term: size (\d+)x(\d+)")
CURSOR = re.compile(rb"term: cursor (\d+) \|(\d+)")
ROW = re.compile(rb"term: row (\d+) \|(.*)")


def convert(raw):
    out = []
    size = (b"0", b"0")
    for line in raw.splitlines():
        out.append(line)
        match = SIZE.search(line)
        if match:
            size = match.groups()
            continue
        match = CURSOR.search(line)
        if match:
            out.append(b"wm: termwin win=0 tty=0 focus=1 cols=%s rows=%s x=0 y=0 ccx=%s ccy=%s" % (size + match.groups()))
            continue
        match = ROW.search(line)
        if match:
            out.append(b"wm: termzeile %s [%s]" % match.groups())
            out.append(b"wm: tw0 %s [%s]" % match.groups())
    return b"\n".join(out) + b"\n"


def main(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    with open(path, "wb") as handle:
        handle.write(convert(raw))


main(sys.argv[1])
