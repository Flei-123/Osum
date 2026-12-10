#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# tools/fat/fatmap.py -- where a FAT32 file lives, for blkdebug error rules.
#
#   fatmap.py <fs.img> <part_lba> data <path> <cluster_index>  -> disk sector of that cluster
#   fatmap.py <fs.img> <part_lba> fat  <path> <cluster_index>  -> disk sector of its FAT entry
# <path> is like /osum.mb or /small (directories work too); 8.3 or long names.
import struct
import sys


def geometry(img):
    bs = img[:512]
    spc = bs[13]
    reserved = struct.unpack_from("<H", bs, 14)[0]
    nfats = bs[16]
    fatsz = struct.unpack_from("<I", bs, 36)[0]
    root = struct.unpack_from("<I", bs, 44)[0]
    return spc, reserved, reserved + nfats * fatsz, root


def chain(img, reserved, first):
    out = []
    c = first
    while 2 <= c < 0x0FFFFFF8:
        out.append(c)
        c = struct.unpack_from("<I", img, reserved * 512 + c * 4)[0] & 0x0FFFFFFF
    return out


def entries(img, spc, data, reserved, first):
    raw = b"".join(img[(data + (c - 2) * spc) * 512:(data + (c - 1) * spc) * 512]
                   for c in chain(img, reserved, first))
    lfn = {}
    for off in range(0, len(raw), 32):
        e = raw[off:off + 32]
        if e[0] == 0:
            break
        if e[0] == 0xE5:
            lfn = {}
            continue
        if e[11] == 0x0F:
            part = e[1:11] + e[14:26] + e[28:32]
            lfn[e[0] & 0x1F] = part.decode("utf-16-le", "ignore").split("\x00")[0]
            continue
        short = (e[0:8].decode("latin-1").rstrip() + "." + e[8:11].decode("latin-1").rstrip()).rstrip(".")
        name = "".join(lfn[k] for k in sorted(lfn)) or short
        lfn = {}
        clus = (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
        yield name.lower(), short.lower(), clus


def lookup(img, path):
    spc, reserved, data, cur = geometry(img)
    for seg in [s for s in path.lower().split("/") if s]:
        hits = [c for n, s, c in entries(img, spc, data, reserved, cur) if seg in (n, s)]
        if not hits:
            sys.exit("fatmap: %s not found" % path)
        cur = hits[0]
    return spc, reserved, data, cur


def main():
    img = open(sys.argv[1], "rb").read()
    part, what, path, index = int(sys.argv[2]), sys.argv[3], sys.argv[4], int(sys.argv[5])
    spc, reserved, data, first = lookup(img, path)
    c = chain(img, reserved, first)[index]
    if what == "data":
        print(part + data + (c - 2) * spc)
    else:
        print(part + reserved + c * 4 // 512)


if __name__ == "__main__":
    main()
