#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Drives /bin/fdeftest through QMP: Enter in the entry, Esc, then Enter in the memo. Facts go to <out>/facts.txt.
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "alttab"))
from drive import Qmp, serial_text, wait_for  # noqa: E402

READY_TIMEOUT_S = 120
KEY_TIMEOUT_S = 15
MEMO_ONE = r'fdeftest: memo_len=1\b'
MEMO_THREE = r'fdeftest: memo_len=3\b'
SETTLE_S = 1.0


def tap_and_wait(q, ser, keys, pattern):
    pos = len(serial_text(ser))
    q.tap(*keys)
    _, hit = wait_for(ser, pattern, pos, KEY_TIMEOUT_S)
    return 1 if hit else 0


def main():
    qmp_path, ser, out = sys.argv[1:4]
    q = Qmp(qmp_path)
    facts = []
    _, ready = wait_for(ser, r"fdeftest: ready", 0, READY_TIMEOUT_S)
    facts.append(f"ready={1 if ready else 0}")
    if ready:
        time.sleep(SETTLE_S)
        facts.append(f"enter_default={tap_and_wait(q, ser, ['ret'], r'fdeftest: key ok')}")
        facts.append(f"esc_cancel={tap_and_wait(q, ser, ['esc'], r'fdeftest: key cancel')}")
        time.sleep(SETTLE_S)
        # the Esc handler moved the focus into the memo: a, Enter, b must give 3 characters
        facts.append(f"memo_a={tap_and_wait(q, ser, ['a'], MEMO_ONE)}")
        q.tap("ret")
        facts.append(f"memo_b={tap_and_wait(q, ser, ['b'], MEMO_THREE)}")
    with open(os.path.join(out, "facts.txt"), "w") as f:
        f.write("\n".join(facts) + "\n")


main()
