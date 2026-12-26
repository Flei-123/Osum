"""Reader for QEMU's blklogwrites file (dm-log-writes format): every write and cache flush a guest sent to a disk."""
import struct
import sys

MAGIC = 0x6A736677736872
FLUSH = 1
DISCARD = 4


def entries(path):
    """Yields (byte offset, data, flags) in the order the guest sent them; a plain flush has no data."""
    with open(path, "rb") as log:
        magic, version, count, size = struct.unpack("<QQQI", log.read(28))
        if magic != MAGIC or version != 1:
            sys.exit("not a write log: " + path)
        log.seek(size)
        for _ in range(count):
            sector, sectors, flags, _data_len = struct.unpack("<QQQQ", log.read(size)[:32])
            length = sectors * size
            data = bytes(length) if flags & DISCARD else log.read(length)
            yield sector * size, data, flags
