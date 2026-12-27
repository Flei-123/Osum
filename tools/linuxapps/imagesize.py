#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""imagesize.py SPEC FLOOR [ENTRY ...] -- disk size in 512-byte blocks for an mkfs spec.

FLOOR is what the gate asks for. The result is larger when the content does not fit: the shared Linux
workdir grows with every new library, and a fixed size then fails with "the disk is full".
"""
import os
import sys

SECTOR = 512
METADATA_PERCENT = 3  # indirect blocks, directories, bitmap
# What the guest writes: profiles, outputs, logs. Firefox fills 128 MiB within minutes; its page log then
# stops and the gate reports lost clicks and keys although the browser is fine.
RUNTIME_BYTES = 512 * 1024 * 1024


def content_bytes(entries):
    total = 0
    for entry in entries:
        _, sep, source = entry.partition("=")
        path = source.rsplit("@", 1)[0]
        # directories ("/usr/@755") and symlinks ("a->b") carry no data
        if sep and os.path.isfile(path):
            total += os.path.getsize(path)
    return total


def blocks_for(entries, floor):
    size = content_bytes(entries)
    needed = size + size * METADATA_PERCENT // 100 + RUNTIME_BYTES
    return max(floor, (needed + SECTOR - 1) // SECTOR)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-8") as spec:
        entries = spec.read().split()
    print(blocks_for(entries + sys.argv[3:], int(sys.argv[2])))


if __name__ == "__main__":
    main()
