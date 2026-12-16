#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derives the Tiger Lake (Gen12.0) command header table from Mesa's genxml.

Usage: python3 -I genxml_packets.py <dir with the genxml *.xml files> > packets12.tsv
       python3 -I genxml_packets.py --check <packets12.tsv>

gen12.xml only lists what changed since gen11.xml (which imports gen9.xml and so on), so the table is built by following the
<import> chain: excluded names drop out, later definitions replace earlier ones. Columns: name, length in dwords (0 =
variable), header dword with the fixed fields and the length field filled in, engine. The checked-in packets12.tsv is the
frozen result for the Mesa release named in build_brw_asm.sh; --check compares the MI headers we already run on silicon
against it, which is what vouches for the generator.
"""
import pathlib
import sys
import xml.etree.ElementTree as ET

DWORD_BITS = 32
LENGTH_FIELD = "DWord Length"
# MI constants the repo already runs on silicon (lib/gpu/intel/micmd.fi; the blitter XY commands are not in genxml). Bits in
# the third column are fields the driver fills in itself (flags, address space, length); every other bit must equal genxml.
PROVEN = (
    ("MI_NOOP", 0x00000000, 0x0),
    ("MI_USER_INTERRUPT", 0x01000000, 0x0),
    ("MI_ARB_CHECK", 0x02800000, 0x0),
    ("MI_BATCH_BUFFER_END", 0x05000000, 0x0),
    ("MI_STORE_DATA_IMM", 0x10000002 | 0x400000, 0x400000),
    ("MI_BATCH_BUFFER_START", 0x18800101, 0x100),
    ("MI_LOAD_REGISTER_IMM", 0x11000000 | 0x1000 | 0x80000 | 0x3, 0x1000 | 0x80000 | 0xff),
)


def load(directory, name):
    root = ET.parse(directory / name).getroot()
    items = {}
    for child in root:
        if child.tag == "import":
            excluded = {e.get("name") for e in child.findall("exclude")}
            items.update({key: el for key, el in load(directory, child.get("name")).items() if key not in excluded})
        elif child.tag == "instruction":
            items[child.get("name")] = child
    return items


def header(el):
    word = 0
    for field in el.findall("field"):
        start, end = int(field.get("start")), int(field.get("end"))
        if end >= DWORD_BITS or field.get("default") is None:
            continue
        word |= int(field.get("default"), 0) << start
    return word


def table(directory):
    out = []
    for name, el in sorted(load(directory, "gen12.xml").items()):
        length = int(el.get("length", "0"))
        word = header(el)
        out.append((name, length, word, el.get("engine", "")))
    return out


def check(path):
    rows = {}
    for line in pathlib.Path(path).read_text().splitlines():
        name, length, word, _engine = line.split("\t")
        rows[name] = (int(length), int(word, 16))
    bad = 0
    for name, ours, free_bits in PROVEN:
        theirs = rows.get(name)
        ok = theirs is not None and (ours & ~free_bits) == (theirs[1] & ~free_bits)
        print(("OK   " if ok else "FAIL ") + "%s: repo constant %#010x, genxml %s" % (name, ours, "missing" if theirs is None else "%#010x" % theirs[1]))
        bad += 0 if ok else 1
    return 1 if bad else 0


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        return check(sys.argv[2])
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for name, length, word, engine in table(pathlib.Path(sys.argv[1])):
        print("%s\t%d\t%#010x\t%s" % (name, length, word, engine))
    return 0


if __name__ == "__main__":
    sys.exit(main())
