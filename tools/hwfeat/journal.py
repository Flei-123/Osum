#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Independent model of the hardware feature journal file (lib/hwfeat/featjrn.fi): writes and reads the 93-byte format.

Usage: journal.py make <hw hex> <state hex> <why hex> <seq> <out file>
       journal.py show <file>     prints hw/state/why/seq or 'invalid'
"""
import sys

JRN_LEN = 93
BODY_LEN = 80


def fnv32(data):
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def render(hw, state, why, seq):
    body = ("osumfeat 1\nhw %016x\nstate %016x\nwhy %08x\nseq %08x\n" % (hw, state, why, seq & 0xFFFFFFFF)).encode()
    assert len(body) == BODY_LEN
    return body + ("sum %08x\n" % fnv32(body)).encode()


def parse(data):
    if len(data) != JRN_LEN or data[:BODY_LEN].count(b"\n") != 5:
        return None
    lines = data.decode("ascii", "replace").split("\n")
    try:
        if lines[0] != "osumfeat 1":
            return None
        key = ("hw", "state", "why", "seq", "sum")
        vals = []
        for want, line in zip(key, lines[1:6]):
            name, val = line.split(" ")
            if name != want or val != val.lower():
                return None
            vals.append(int(val, 16))
        if vals[4] != fnv32(data[:BODY_LEN]):
            return None
        return tuple(vals[:4])
    except (ValueError, IndexError):
        return None


def main():
    if len(sys.argv) == 7 and sys.argv[1] == "make":
        data = render(int(sys.argv[2], 16), int(sys.argv[3], 16), int(sys.argv[4], 16), int(sys.argv[5]))
        open(sys.argv[6], "wb").write(data)
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == "show":
        got = parse(open(sys.argv[2], "rb").read())
        print("invalid" if got is None else "hw=%016x state=%016x why=%08x seq=%d" % got)
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
