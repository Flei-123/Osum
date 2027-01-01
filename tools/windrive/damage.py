#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""damage.py <disk> <seed>: flips bytes where the drivers parse: NTFS boot sector, $MFT and its neighbourhood, or the
BitLocker boot sector and metadata. Partition offsets are the ones of mkdisk.sh."""
import random
import struct
import sys

NTFS_START = 2 * 1024 * 1024
LOCKED_START = 202 * 1024 * 1024
MFT_SPAN = 512 * 1024
METADATA_SPAN = 2048


def scatter(disk, rng, start, span, count):
    for _ in range(count):
        disk.seek(start + rng.randrange(span))
        kind = rng.randrange(3)
        if kind == 0:
            disk.write(bytes([rng.randrange(256)]))
        elif kind == 1:
            disk.write(b"\xff" * rng.choice((2, 4, 8)))
        else:
            disk.write(rng.randbytes(rng.choice((4, 16, 64))))


def mft_offset(disk):
    disk.seek(NTFS_START)
    boot = disk.read(512)
    sector, per_cluster = struct.unpack_from("<HB", boot, 11)
    return NTFS_START + struct.unpack_from("<Q", boot, 48)[0] * sector * per_cluster


def main():
    seed = int(sys.argv[2])
    rng = random.Random(seed)
    with open(sys.argv[1], "r+b") as disk:
        target = seed % 4
        if target == 0:
            scatter(disk, rng, NTFS_START + 11, 70, rng.randrange(1, 4))
        elif target == 1:
            scatter(disk, rng, mft_offset(disk), MFT_SPAN, rng.choice((20, 200, 2000)))
        elif target == 2:
            scatter(disk, rng, NTFS_START + 4096, 16 * 1024 * 1024, 4000)
        else:
            disk.seek(LOCKED_START + 176)
            copies = struct.unpack("<3Q", disk.read(24))
            for offset in copies:
                scatter(disk, random.Random(seed), LOCKED_START + offset, METADATA_SPAN, rng.randrange(1, 40))


main()
