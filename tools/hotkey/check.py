#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os, re, sys

out = sys.argv[1]
ser = open(os.path.join(out, 'serial.txt'), 'rb').read().decode('latin1').split('\n')
ok = bad = 0


def chk(cond, msg):
    global ok, bad
    if cond:
        ok += 1
        print('  OK    ' + msg)
    else:
        bad += 1
        print('  FAIL  ' + msg)


states = []
for ln in ser:
    m = re.search(r'term: tabs (\d+) \| ?(\d+)', ln)
    if m:
        st = (int(m.group(1)), int(m.group(2)))
        if not states or states[-1] != st:
            states.append(st)
print('== witnesses ==')
chk(states.count((2, 1)) >= 1, 'A: Ctrl+Shift+T as a burst on a focused terminal makes a tab (%d times)' % states.count((2, 1)))
chk(len(states) > 0 and states[-1][0] == 1 and (2, 1) in states, 'B: the tab closed again (%s)' % states)
print('%d ok, %d fail' % (ok, bad))
sys.exit(1 if bad else 0)
