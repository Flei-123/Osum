#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import struct
import sys

REGION_RE = re.compile(r"OperationRegion \((\w+), SystemMemory, (0x[0-9A-Fa-f]+|\w+), (0x[0-9A-Fa-f]+|\w+)\)")
NAME_RE = re.compile(r"Name \((\w+), (0x[0-9A-Fa-f]+)\)")
FIELD_RE = re.compile(r"^\s*(\w*),\s+(\d+),?")
OFFSET_RE = re.compile(r"^\s*Offset \((0x[0-9A-Fa-f]+)\)")


def resolve(token, names):
    if token.startswith("0x"):
        return int(token, 16)
    return names[token]


def parse_regions(text):
    names = {m.group(1): int(m.group(2), 16) for m in NAME_RE.finditer(text)}
    lines = text.splitlines()
    regions = {}
    for i, line in enumerate(lines):
        m = REGION_RE.search(line)
        if not m or not m.group(2).startswith(("0x",)) and m.group(2) not in names:
            continue
        name = m.group(1)
        base = resolve(m.group(2), names)
        length = resolve(m.group(3), names)
        fields = {}
        j = i + 1
        while j < len(lines) and "Field (" not in lines[j]:
            j += 1
        if j >= len(lines) or ("Field (" + name) not in lines[j]:
            continue
        j += 2
        bit = 0
        while j < len(lines) and lines[j].strip() != "}":
            om = OFFSET_RE.match(lines[j])
            if om:
                bit = int(om.group(1), 16) * 8
            else:
                fm = FIELD_RE.match(lines[j])
                if fm:
                    if fm.group(1):
                        fields[fm.group(1)] = (bit, int(fm.group(2)))
                    bit += int(fm.group(2))
            j += 1
        regions[name] = (base, length, fields)
    return regions


def build(regions, assigns):
    images = {}
    for assign in assigns:
        key, value = assign.split("=")
        reg, field = key.split(".")
        base, length, fields = regions[reg]
        bit, bits = fields[field]
        image = images.setdefault(reg, bytearray(length))
        if bit % 8 != 0 or bits % 8 != 0:
            raise SystemExit("unaligned field " + key)
        image[bit // 8:bit // 8 + bits // 8] = int(value, 0).to_bytes(bits // 8, "little")
    return images


def main():
    text = open(sys.argv[1]).read()
    regions = parse_regions(text)
    mode = sys.argv[2]
    if mode == "list":
        for name, (base, length, fields) in regions.items():
            print(name, hex(base), hex(length), len(fields))
    elif mode == "field":
        reg, field = sys.argv[3].split(".")
        base, length, fields = regions[reg]
        bit, bits = fields[field]
        print(hex(base + bit // 8), bits)
    elif mode == "args":
        outdir = sys.argv[3]
        images = build(regions, sys.argv[4:])
        parts = []
        for reg, image in images.items():
            path = "%s/%s.bin" % (outdir, reg)
            open(path, "wb").write(bytes(image))
            parts.append("-device loader,file=%s,addr=%d,force-raw=on" % (path, regions[reg][0]))
        print(" ".join(parts))


if __name__ == "__main__":
    main()
