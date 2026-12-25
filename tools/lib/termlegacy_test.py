#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys

from termlegacy import convert

DUMP = b"term: size 8x3\nterm: cursor 0 |2\nterm: row 0 |a\nterm: row 1 |b\nterm: row 2 |c\n"
CASES = {
    "complete dump": (DUMP, 1),
    "log ends between rows": (DUMP + DUMP[:-14], 1),
    "log ends inside the last row": (DUMP + DUMP[:-2], 1),
    "short dump followed by another": (DUMP[:-14] + DUMP, 2),
}


def main() -> int:
    failed = 0
    for name, (log, headers) in CASES.items():
        found = convert(log).count(b"wm: termwin ")
        if found != headers:
            print("FAIL termlegacy %s: %d witnessed dumps, want %d" % (name, found, headers))
            failed = 1
    return failed


sys.exit(main())
