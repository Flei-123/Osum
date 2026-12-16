#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Rewrites the [u8; N] length of `var x: [u8; N] = "..."` string literals to the unescaped length."""
import re
import sys

PATTERN = re.compile(r'(var \w+: \[u8; )(\d+)(\] = ")((?:[^"\\]|\\.)*)(")')


def unescaped_len(text):
    return len(re.sub(r"\\x[0-9a-fA-F]{2}|\\.", "x", text))


for path in sys.argv[1:]:
    src = open(path).read()
    out = PATTERN.sub(lambda m: m.group(1) + str(unescaped_len(m.group(4))) + m.group(3) + m.group(4) + m.group(5), src)
    if out != src:
        open(path, "w").write(out)
        print("fixed", path)
