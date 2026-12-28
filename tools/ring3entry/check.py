#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage: check.py <file.s> ...

Ring 0 takes an interrupt on the current stack. A routine that loads the user's rsp from a register and leaves through
sysret must therefore switch interrupts off before that load (the syscall way out runs with IF masked by MSR_SFMASK).
Prints one line per routine, exit code 1 if one of them does not."""

import re
import sys

LABEL = re.compile(r"^([A-Za-z_]\w*):")
LOADS_RSP = re.compile(r"^movq\s+%r\w+,\s*%rsp$")


def routines(path):
    """(name, instructions) of every global label, comments removed."""
    text = re.sub(r"/\*.*?\*/", "", open(path).read(), flags=re.S)
    name, body = None, []
    for line in text.splitlines():
        label = LABEL.match(line)
        if label:
            if name:
                yield name, body
            name, body = label.group(1), []
        elif line.strip():
            body.append(line.strip())
    if name:
        yield name, body


def verdict(body):
    """None: the rule does not apply. Otherwise whether it holds."""
    loads = [i for i, op in enumerate(body) if LOADS_RSP.match(op)]
    if not loads or "sysretq" not in body[loads[0]:]:
        return None
    return "cli" in body[:loads[0]]


def main(paths):
    found = [(path, name, verdict(body)) for path in paths for name, body in routines(path)]
    ruled = [entry for entry in found if entry[2] is not None]
    for path, name, holds in ruled:
        print("%s %s %s" % ("ok " if holds else "BAD", name, path))
    return 0 if ruled and all(holds for _, _, holds in ruled) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
