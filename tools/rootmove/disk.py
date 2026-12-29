#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Host view of the test disk: partition table, checksums of foreign areas, the encryption header."""
import hashlib
import struct
import sys

SECTOR = 512
KIND = {0x01: "ofs", 0x02: "pending", 0x03: "move", 0x04: "old"}
OFS_TAIL = bytes.fromhex("8e756d6f72694f53")
CRYPT_MAGIC = b"OSUMCRYPT"
LAYOUT_AT, SUM_AT, HEADER_BYTES = 0x50, 0x30, 4096


def partitions(f):
    f.seek(SECTOR)
    head = f.read(SECTOR)
    entry_lba, count = struct.unpack_from("<Q", head, 72)[0], struct.unpack_from("<I", head, 80)[0]
    f.seek(entry_lba * SECTOR)
    table = f.read(count * 128)
    for i in range(count):
        e = table[i * 128:(i + 1) * 128]
        if any(e[:16]):
            first, last = struct.unpack_from("<QQ", e, 32)
            kind = KIND.get(e[6], "?") if e[:6] == b"MUSOFO" and e[8:16] == OFS_TAIL else "other"
            yield i + 1, first, last - first + 1, kind


def checksum(f, first, sectors):
    digest = hashlib.sha256()
    f.seek(first * SECTOR)
    left = sectors * SECTOR
    while left:
        block = f.read(min(left, 1 << 20))
        digest.update(block)
        left -= len(block)
    return digest.hexdigest()


def encrypted_root(f):
    return next(p for p in partitions(f) if p[3] == "ofs")


def header(f, first):
    f.seek(first * SECTOR)
    return bytearray(f.read(HEADER_BYTES))


def set_layout(f, layout):
    first = encrypted_root(f)[1]
    h = header(f, first)
    assert h.startswith(CRYPT_MAGIC)
    struct.pack_into("<I", h, LAYOUT_AT, layout)
    h[SUM_AT:SUM_AT + 32] = bytes(32)
    h[SUM_AT:SUM_AT + 32] = hashlib.sha256(h).digest()
    f.seek(first * SECTOR)
    f.write(h)


def main():
    image, command = sys.argv[1], sys.argv[2]
    with open(image, "r+b") as f:
        if command == "table":
            for number, first, sectors, kind in partitions(f):
                print(number, first, sectors, kind)
        elif command == "sum":
            print(checksum(f, int(sys.argv[3]), int(sys.argv[4])))
        elif command == "header":
            h = header(f, encrypted_root(f)[1])
            slots = sum(struct.unpack_from("<I", h, 0x100 + i * 256)[0] for i in range(8))
            print("magic" if h.startswith(CRYPT_MAGIC) else "plain",
                  "slots", slots, "layout", struct.unpack_from("<I", h, LAYOUT_AT)[0])
        elif command == "set-layout":
            set_layout(f, int(sys.argv[3]))


if __name__ == "__main__":
    main()
