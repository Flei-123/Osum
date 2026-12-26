#!/usr/bin/env python3
"""Checks that a shrink flushes the drive cache after every write: a power cut may otherwise keep a later write and lose
an earlier one.

usage: flushorder.py <write.log> [--drop-flushes]
--drop-flushes is the counter-proof: the same log as if the guest had never flushed.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
import writelog

SECTOR = 512


def main():
    drop = "--drop-flushes" in sys.argv[2:]
    writes = unflushed = 0
    dirty = False
    end = None
    for offset, data, flags in writelog.entries(sys.argv[1]):
        if data:
            # The kernel sends a long write (the GPT entry array) in pieces. Their order does not matter: the header with
            # the array's checksum follows after a flush. That header may sit right behind the array, but is one sector.
            piece = dirty and offset == end and len(data) > SECTOR
            end = offset + len(data)
            if piece:
                continue
            writes += 1
            unflushed += dirty
            dirty = True
        elif flags & writelog.FLUSH and not drop:
            dirty = False
    unflushed += dirty
    print("%d writes, %d not flushed before the next one" % (writes, unflushed))
    sys.exit(0 if writes and not unflushed else 1)


main()
