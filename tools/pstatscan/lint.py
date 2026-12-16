# SPDX-License-Identifier: GPL-2.0-only
"""Finds task-table scans (loops over SYS_PSTAT P_STATE) that stop before the last slot.

The kernel task table has 512 slots (ksproc.MAX_TASKS). A scan bounded below that misses every
task in a higher slot: on a Surface the taskbar sits in slot 32, so `ota boot` never found it
and never confirmed a trial. Usage: lint.py <root> <baseline file>; prints one path per flagged file.
"""
import os
import re
import subprocess
import sys

TABLE_SLOTS = 512
LOOK_BACK = 8
STATE_READ = re.compile(r"SYS_PSTAT\s*,\s*(\w+)\s*,\s*ulib\.P_STATE")
CONST = re.compile(r"^\s*const\s+(\w+)\s*:\s*u64\s*=\s*(\d+)", re.M)


def source_files(root):
    listing = subprocess.check_output(["git", "-C", root, "ls-files", "kernel/user"], text=True)
    return [f for f in listing.split() if f.endswith(".fi")]


def bound_value(token, consts):
    if token.isdigit():
        return int(token)
    return consts.get(token)


def scan_file(root, rel):
    with open(os.path.join(root, rel), "r", encoding="utf-8", errors="ignore") as handle:
        text = handle.read()
    consts = {name: int(value) for name, value in CONST.findall(text)}
    lines = text.splitlines()
    for number, line in enumerate(lines):
        state_read = STATE_READ.search(line)
        if not state_read:
            continue
        # The scan loop is the `while` over the same index variable that is handed to P_STATE.
        loop = re.compile(r"\bwhile\s+%s\s*<\s*(\w+)" % re.escape(state_read.group(1)))
        for back in range(number, max(number - LOOK_BACK, -1), -1):
            found = loop.search(lines[back])
            if not found:
                continue
            value = bound_value(found.group(1), consts)
            if value is not None and value < TABLE_SLOTS:
                return True
            break
    return False


def main():
    root, baseline_file = sys.argv[1], sys.argv[2]
    with open(baseline_file, "r", encoding="utf-8") as handle:
        baseline = {l.strip() for l in handle if l.strip() and not l.startswith("#")}
    flagged = sorted(rel for rel in source_files(root) if scan_file(root, rel))
    for rel in flagged:
        print(rel)
    new = [rel for rel in flagged if rel not in baseline]
    stale = sorted(baseline - set(flagged))
    for rel in new:
        print("NEW  %s: task-table scan stops before slot %d" % (rel, TABLE_SLOTS), file=sys.stderr)
    for rel in stale:
        print("STALE %s: no longer flagged, remove it from the baseline" % rel, file=sys.stderr)
    return 1 if new or stale else 0


sys.exit(main())
