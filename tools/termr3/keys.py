# SPDX-License-Identifier: GPL-2.0-only
"""Checks of the terminal key gate: reads the `term: row` dumps of keys.sh."""
import re
import sys

ROW = re.compile(rb"term: row (\d+) \|(.*)")
SIZE = re.compile(rb"term: size (\d+)x(\d+)")

ok = bad = 0


def chk(cond, msg):
    global ok, bad
    if cond:
        ok += 1
        print("  OK    " + msg)
    else:
        bad += 1
        print("  FAIL  " + msg)


def snapshots(data):
    snaps, cur = [], None
    for line in data.splitlines():
        if SIZE.search(line):
            cur = []
            snaps.append(cur)
            continue
        m = ROW.search(line)
        if m and cur is not None:
            cur.append(m.group(2))
    return snaps


def main():
    data = open(sys.argv[1], "rb").read()
    snaps = snapshots(data)
    rows = [r for s in snaps for r in s]
    print("snapshots=%d rows=%d" % (len(snaps), len(rows)))
    runs = [len(m.group(0)) for r in rows for m in re.finditer(rb"a{2,}", r)]
    longest = max(runs or [0])
    chk(longest >= 8, "held letter repeats (longest run of 'a' = %d, need >= 8)" % longest)
    chk(longest <= 80, "held letter stops at key up (longest run %d <= 80)" % longest)
    chk(any(b"Xecho" in r for r in rows), "held Left moved the cursor to the line start (X typed before 'echo')")
    texts = [b"\n".join(s) for s in snaps]
    refused = max([t.count(b"cannot run") for t in texts] or [0])
    chk(refused >= 3, "Ctrl+C copied the selection and Ctrl+V pasted it into the shell (%d lines)" % refused)
    chk(any(t.count(b"ALIVE-AFTER-CTRL-C") >= 2 for t in texts), "Ctrl+C without selection interrupts, shell stays alive")
    print("== result ==")
    print("  %d ok, %d fail" % (ok, bad))
    return 1 if bad else 0


sys.exit(main())
