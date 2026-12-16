#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Resolve module-relative offsets from the kernel fault log to symbols of an .omod file.

Usage: modaddr.py <file.omod> <offset> [<offset> ...]
The offsets are the second value of `<module>: fault vec,offset:` and the first of `<module>: caller off,sp:`.
The layout mirrors kernel/ldr/module.fi elf_place: SHF_ALLOC sections packed in order with their alignment.
"""
import struct
import sys

HDR_LEN = 64
SHF_ALLOC = 2
SHT_SYMTAB = 2
SHT_NOBITS = 8
STT_FUNC = 2
STT_OBJECT = 1


def sections(elf):
    shoff = struct.unpack_from("<Q", elf, 40)[0]
    shnum = struct.unpack_from("<H", elf, 60)[0]
    out = []
    for i in range(shnum):
        name, typ, flags, _addr, off, size, link, _info, align, entsize = struct.unpack_from("<IIQQQQIIQQ", elf, shoff + i * 64)
        out.append({"type": typ, "flags": flags, "off": off, "size": size, "link": link, "align": max(align, 1)})
    return out


def layout(secs):
    pos = 0
    for sec in secs[1:]:
        sec["place"] = None
        if sec["flags"] & SHF_ALLOC:
            pos = (pos + sec["align"] - 1) // sec["align"] * sec["align"]
            sec["place"] = pos
            pos += sec["size"]
    return pos


def symbols(elf, secs):
    table = next(s for s in secs if s["type"] == SHT_SYMTAB)
    strtab = secs[table["link"]]
    found = []
    for i in range(table["size"] // 24):
        name, info, _other, shndx, value, size = struct.unpack_from("<IBBHQQ", elf, table["off"] + i * 24)
        if shndx == 0 or shndx >= len(secs) or info & 0xF not in (STT_FUNC, STT_OBJECT):
            continue
        place = secs[shndx].get("place")
        if place is None:
            continue
        start = strtab["off"] + name
        text = elf[start:elf.index(b"\0", start)].decode()
        found.append((place + value, size, text))
    return sorted(found)


def resolve(found, offset):
    best = None
    for start, size, text in found:
        if start <= offset and (best is None or start > best[0]):
            best = (start, size, text)
    return best


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    data = open(sys.argv[1], "rb").read()
    length = struct.unpack_from("<Q", data, 16)[0]
    elf = data[HDR_LEN:HDR_LEN + length]
    secs = sections(elf)
    layout(secs)
    found = symbols(elf, secs)
    for arg in sys.argv[2:]:
        offset = int(arg, 0)
        best = resolve(found, offset)
        if best:
            print("%#x %s+%#x (size %#x)" % (offset, best[2], offset - best[0], best[1]))
        else:
            print("%#x unresolved" % offset)


main()
