#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Reads the serial log of a taskbar run with `damage_check`: every partial bar pass was compared with a
# full pass ("taskbar: damage check n=<k> diff=<pixels>"). usage: check.py <serial.txt> ok|mutant
import re
import sys

MIN_CHECKS = 8
log = open(sys.argv[1], errors="replace").read()
mode = sys.argv[2]
lines = re.findall(r"taskbar: damage check n=(\d+) diff=(\d+)", log)
bad = [l for l in lines if int(l[1]) != 0]
failed = 0


def check(cond, good, wrong):
    global failed
    if cond:
        print("  OK    " + good)
    else:
        print("  FAIL  " + wrong)
        failed += 1


check(len(lines) >= MIN_CHECKS, "%d partial passes checked" % len(lines),
      "only %d partial passes checked (need %d)" % (len(lines), MIN_CHECKS))
if mode == "ok":
    check(not bad, "partial and full pass identical in all %d checks" % len(lines),
          "%d of %d partial passes differ from the full pass (first: %s)" % (len(bad), len(lines), bad[:1]))
else:
    check(bad, "counter-proof: %d passes differ without the overlay repaint" % len(bad),
          "counter-proof: no difference without the overlay repaint (the check measures nothing)")
print("BARDAMAGE-CHECK: %d failed" % failed)
sys.exit(1 if failed else 0)
