import binascii
import struct
import sys

SECTOR = 512
GPT_HEADER_LBA = 1
ENTRY_TYPE_BYTES = 16
OFS_PENDING_TYPE = bytes.fromhex("4d55534f464f02538e756d6f72694f53")
OFS_TYPE = bytes.fromhex("4d55534f464f01538e756d6f72694f53")
ROOT_ENTRY_INDEX = 1


def crc32(data):
    return binascii.crc32(data) & 0xFFFFFFFF


def read_header(handle, lba):
    handle.seek(lba * SECTOR)
    return bytearray(handle.read(SECTOR))


def write_crcs(handle, header_lba):
    header = read_header(handle, header_lba)
    entries_lba, count, size = struct.unpack_from("<QII", header, 72)
    handle.seek(entries_lba * SECTOR)
    table = handle.read(count * size)
    struct.pack_into("<I", header, 88, crc32(table))
    struct.pack_into("<I", header, 16, 0)
    header_size = struct.unpack_from("<I", header, 12)[0]
    struct.pack_into("<I", header, 16, crc32(bytes(header[:header_size])))
    handle.seek(header_lba * SECTOR)
    handle.write(header)


def set_root_type(handle, header_lba, type_bytes):
    header = read_header(handle, header_lba)
    entries_lba, _count, size = struct.unpack_from("<QII", header, 72)
    handle.seek(entries_lba * SECTOR + ROOT_ENTRY_INDEX * size)
    handle.write(type_bytes)
    write_crcs(handle, header_lba)


def backup_lba(handle):
    return struct.unpack_from("<Q", read_header(handle, GPT_HEADER_LBA), 32)[0]


def make_root_type(path, type_bytes):
    with open(path, "r+b") as handle:
        assert len(type_bytes) == ENTRY_TYPE_BYTES
        set_root_type(handle, GPT_HEADER_LBA, type_bytes)
        backup = backup_lba(handle)
        header = read_header(handle, backup)
        entries_lba, _count, size = struct.unpack_from("<QII", header, 72)
        handle.seek(entries_lba * SECTOR + ROOT_ENTRY_INDEX * size)
        handle.write(type_bytes)
        write_crcs(handle, backup)


def zero_root(path, start_sector):
    with open(path, "r+b") as handle:
        handle.seek(start_sector * SECTOR)
        handle.write(bytes(1 << 20))


if __name__ == "__main__":
    action, path = sys.argv[1], sys.argv[2]
    if action == "pending":
        make_root_type(path, OFS_PENDING_TYPE)
    elif action == "osum":
        make_root_type(path, OFS_TYPE)
    elif action == "zeroroot":
        zero_root(path, int(sys.argv[3]))
    else:
        raise SystemExit("usage: mkvariants.py pending|osum|zeroroot <img> [start-sector]")
