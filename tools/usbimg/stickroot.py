import struct
import sys

SECTOR = 512
GPT_SIGNATURE = b"EFI PART"
ROOT_PARTITION_INDEX = 1
COPY_CHUNK = 1 << 22


def gpt_partitions(handle):
    handle.seek(SECTOR)
    header = handle.read(92)
    if header[:8] != GPT_SIGNATURE:
        return None
    entries_lba, count, size = struct.unpack_from("<QII", header, 72)
    handle.seek(entries_lba * SECTOR)
    table = handle.read(count * size)
    found = []
    for index in range(count):
        entry = table[index * size:(index + 1) * size]
        first, last = struct.unpack_from("<QQ", entry, 32)
        if entry[:16] != bytes(16):
            found.append((first, last - first + 1))
    return found


def mbr_partitions(handle):
    handle.seek(446)
    table = handle.read(64)
    found = []
    for index in range(4):
        _, _, _, _, kind, _, _, _, first, count = struct.unpack_from("<B3sB3sII", table, index * 16)
        if kind != 0 and count != 0:
            found.append((first, count))
    return found


def root_partition(handle):
    found = gpt_partitions(handle) or mbr_partitions(handle)
    if len(found) <= ROOT_PARTITION_INDEX:
        raise SystemExit("stickroot: image has no second partition")
    return found[ROOT_PARTITION_INDEX]


def extract(image, out):
    with open(image, "rb") as src, open(out, "wb") as dst:
        first, count = root_partition(src)
        src.seek(first * SECTOR)
        left = count * SECTOR
        while left > 0:
            chunk = src.read(min(COPY_CHUNK, left))
            if not chunk:
                break
            dst.write(chunk)
            left -= len(chunk)
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: stickroot.py <usb.img> <root.img>")
    extract(sys.argv[1], sys.argv[2])
