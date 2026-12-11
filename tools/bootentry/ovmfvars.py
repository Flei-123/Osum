#!/usr/bin/env python3
"""Print BootOrder and every Boot#### load option stored in an OVMF VARS file.

Output lines (stable, grep-friendly):
  BootOrder 0003,0000,0001
  Boot0003 desc=OrientOS file=\\EFI\\osum\\BOOTX64.EFI hd=1
"""
import struct
import sys
import uuid

AUTH_STORE = uuid.UUID("aaf32c78-947b-439a-a180-2e144ec37792").bytes_le
PLAIN_STORE = uuid.UUID("ddcf3616-3275-4164-98b6-fe85707ffe7d").bytes_le
GLOBAL = uuid.UUID("8be4df61-93ca-11d2-aa0d-00e098032b8c").bytes_le
START_ID = 0x55AA
STORE_HEADER = 28
AUTH_HEADER = 60
PLAIN_HEADER = 32
# A live variable is VAR_ADDED; while being replaced it is ADDED & IN_DELETED_TRANSITION.
LIVE_STATES = (0x3F, 0x3E)


def align4(n):
    return (n + 3) & ~3


def variables(blob):
    auth = blob.find(AUTH_STORE)
    start = auth if auth >= 0 else blob.find(PLAIN_STORE)
    if start < 0:
        raise SystemExit("ovmfvars: no variable store found")
    header = AUTH_HEADER if auth >= 0 else PLAIN_HEADER
    sizes_at = 36 if auth >= 0 else 8
    pos = align4(start + STORE_HEADER)
    found = {}
    while pos + header <= len(blob) and struct.unpack_from("<H", blob, pos)[0] == START_ID:
        state = blob[pos + 2]
        name_size, data_size = struct.unpack_from("<II", blob, pos + sizes_at)
        guid = blob[pos + sizes_at + 8:pos + sizes_at + 24]
        name_at = pos + header
        name = blob[name_at:name_at + name_size].decode("utf-16-le").rstrip("\0")
        data = blob[name_at + name_size:name_at + name_size + data_size]
        if state in LIVE_STATES and guid == GLOBAL:
            found[name] = data
        pos = align4(name_at + name_size + data_size)
    return found


def describe(option):
    path_size = struct.unpack_from("<H", option, 4)[0]
    end = 6
    while option[end:end + 2] != b"\0\0":
        end += 2
    desc = option[6:end].decode("utf-16-le")
    path = option[end + 2:end + 2 + path_size]
    file_name, has_hd, pos = "-", 0, 0
    while pos + 4 <= len(path) and path[pos] != 0x7F:
        kind, sub, length = path[pos], path[pos + 1], struct.unpack_from("<H", path, pos + 2)[0]
        if length < 4:
            break
        if kind == 4 and sub == 1:
            has_hd = 1
        if kind == 4 and sub == 4:
            file_name = path[pos + 4:pos + length].decode("utf-16-le").rstrip("\0")
        pos += length
    return "desc=%s file=%s hd=%d" % (desc, file_name, has_hd)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: ovmfvars.py <OVMF_VARS.fd>")
    with open(sys.argv[1], "rb") as f:
        found = variables(f.read())
    order = found.get("BootOrder", b"")
    nums = struct.unpack("<%dH" % (len(order) // 2), order[:len(order) // 2 * 2])
    print("BootOrder " + ",".join("%04X" % n for n in nums))
    for name in sorted(found):
        if len(name) == 8 and name.startswith("Boot") and name != "BootNext":
            print("%s %s" % (name, describe(found[name])))


if __name__ == "__main__":
    main()
