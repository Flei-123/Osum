#!/usr/bin/env python3
"""order_check.py <image> <write log> [largest transaction]

Reads a QEMU blklogwrites log and checks the data=ordered rule at the block
device: when a commit record is issued, every write outside the journal that
was issued before it has been made durable by a flush.
With a limit it also fails if a transaction holds more blocks than that: an
allocator that journals the bitmap blocks it only scanned shows up here.
One line "BEFUND ..." per broken commit; exit 1 if there is one, 2 if the log
holds nothing to judge.
"""
import struct
import sys

from check import BS, COMMIT_MAGIC, HEAD_MAGIC, Image_2

LOG_MAGIC = 0x6A736677736872
FLUSH, FUA, DISCARD, MARK = 1, 2, 4, 8
# Offset of the commit block inside the journal area (jstate.commit_blk).
COMMIT_OFFSET = 521
SHOWN = 8


def entries(log):
    """Yields (first block, block count, flags, data) for every logged request."""
    magic, _version, count, sector = struct.unpack("<QQQI", log.read(28))
    if magic != LOG_MAGIC:
        raise ValueError("not a blklogwrites log")
    at = sector
    for _ in range(count):
        log.seek(at)
        head = log.read(32)
        if len(head) < 32:
            return
        first, n, flags, _data_len = struct.unpack("<QQQQ", head)
        payload = 0 if flags & DISCARD else n * sector
        log.seek(at + sector)
        data = log.read(payload)
        at += sector + payload
        yield first * sector // BS, n * sector // BS, flags, data


def record(first, n, data, blk, magic):
    """The journal record with this magic written to block blk, or None."""
    if not first <= blk < first + n:
        return None
    at = data[(blk - first) * BS:(blk - first + 1) * BS]
    return at if int.from_bytes(at[:8], "little") == magic else None


def check(image_path, log_path):
    image = Image_2(image_path)
    journal = range(image.jstart, image.jstart + image.jblocks)
    commit_blk = image.jstart + COMMIT_OFFSET
    pending, commits, data_writes, broken, largest = [], 0, 0, [], 0
    with open(log_path, "rb") as log:
        for first, n, flags, data in entries(log):
            if flags & FLUSH:
                pending = []
            head = record(first, n, data, image.jstart, HEAD_MAGIC)
            if head:
                largest = max(largest, int.from_bytes(head[16:24], "little"))
            if record(first, n, data, commit_blk, COMMIT_MAGIC):
                commits += 1
                if pending:
                    broken.append((commits, len(pending), pending[:4]))
            if n and first not in journal and not flags & (FUA | DISCARD | MARK):
                pending.append(first)
                data_writes += first >= image.data
    return commits, data_writes, broken, largest


def main():
    commits, data_writes, broken, largest = check(sys.argv[1], sys.argv[2])
    limit = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    oversized = limit and largest > limit
    if oversized:
        print("BEFUND transaction of %d blocks, limit %d" % (largest, limit))
    for number, count, blocks in broken[:SHOWN]:
        print("BEFUND commit %d: %d writes not flushed, first blocks %s"
              % (number, count, blocks))
    print("commits=%d data_writes=%d broken=%d largest=%d"
          % (commits, data_writes, len(broken), largest))
    if not commits or not data_writes:
        return 2
    return 1 if broken or oversized else 0


if __name__ == "__main__":
    sys.exit(main())
