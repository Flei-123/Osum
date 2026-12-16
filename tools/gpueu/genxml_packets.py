#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derives the Tiger Lake (Gen12.0) command header table from Mesa's genxml.

Usage: python3 -I genxml_packets.py <dir with the genxml *.xml files> > packets12.tsv
       python3 -I genxml_packets.py --check <packets12.tsv>

gen12.xml only lists what changed since gen11.xml (which imports gen9.xml and so on), so the table is built by following the
<import> chain: excluded names drop out, later definitions replace earlier ones. Columns: name, length in dwords (0 =
variable), header dword with the fixed fields and the length field filled in, engine. The checked-in packets12.tsv is the
frozen result for the Mesa release named in build_brw_asm.sh; --check compares every MI, PIPE_CONTROL and 3D command header
the repo emits against it, which vouches for both the generator and every Gen12 packet constant in lib/gpu/intel/.
"""
import pathlib
import sys
import xml.etree.ElementTree as ET

DWORD_BITS = 32
LENGTH_FIELD = "DWord Length"
# Command headers the repo emits (lib/gpu/intel/{micmd,pipe12,rcs3d12}.fi). Bits in the third column are driver-filled
# fields (flags, address space, variable length, sub-opcode offsets); every fixed header bit must equal genxml.
PROVEN = (
    ("MI_NOOP", 0x00000000, 0x0),
    ("MI_USER_INTERRUPT", 0x01000000, 0x0),
    ("MI_ARB_CHECK", 0x02800000, 0x0),
    ("MI_BATCH_BUFFER_END", 0x05000000, 0x0),
    ("MI_STORE_DATA_IMM", 0x10000002 | 0x400000, 0x400000),
    ("MI_BATCH_BUFFER_START", 0x18800101, 0x100),
    ("MI_LOAD_REGISTER_IMM", 0x11000000 | 0x1000 | 0x80000 | 0x3, 0x1000 | 0x80000 | 0xff),
    # E4c PIPE_CONTROL (lib/gpu/intel/pipe12.fi)
    ("PIPE_CONTROL", 0x7a000004, 0x0),
    # E4d Gen12 3D pipeline headers (lib/gpu/intel/rcs3d12.fi)
    ("PIPELINE_SELECT", 0x69040300, 0xff03),
    ("STATE_BASE_ADDRESS", 0x61010014, 0x0),
    ("3DSTATE_BINDING_TABLE_POOL_ALLOC", 0x79190002, 0x0),
    ("3DSTATE_PUSH_CONSTANT_ALLOC_VS", 0x79120000, 0x0),
    ("3DSTATE_PUSH_CONSTANT_ALLOC_HS", 0x79130000, 0x0),
    ("3DSTATE_PUSH_CONSTANT_ALLOC_DS", 0x79140000, 0x0),
    ("3DSTATE_PUSH_CONSTANT_ALLOC_GS", 0x79150000, 0x0),
    ("3DSTATE_PUSH_CONSTANT_ALLOC_PS", 0x79160000, 0x0),
    ("3DSTATE_CONSTANT_ALL", 0x786d1f00, 0x1f00),
    ("3DSTATE_URB_VS", 0x78300000, 0x0),
    ("3DSTATE_URB_HS", 0x78310000, 0x0),
    ("3DSTATE_URB_DS", 0x78320000, 0x0),
    ("3DSTATE_URB_GS", 0x78330000, 0x0),
    ("3DSTATE_DRAWING_RECTANGLE", 0x79000002, 0x0),
    ("3DSTATE_AA_LINE_PARAMETERS", 0x790a0001, 0x0),
    ("3DSTATE_POLY_STIPPLE_OFFSET", 0x79060000, 0x0),
    ("3DSTATE_WM_CHROMAKEY", 0x784c0000, 0x0),
    ("3DSTATE_WM_HZ_OP", 0x78520003, 0x0),
    ("3DSTATE_MULTISAMPLE", 0x780d0000, 0x0),
    ("3DSTATE_SAMPLE_MASK", 0x78180000, 0x0),
    ("3DSTATE_WM_DEPTH_STENCIL", 0x784e0002, 0x0),
    ("3DSTATE_DEPTH_BOUNDS", 0x78710002, 0x0),
    ("3DSTATE_DEPTH_BUFFER", 0x78050006, 0x0),
    ("3DSTATE_STENCIL_BUFFER", 0x78060006, 0x0),
    ("3DSTATE_HIER_DEPTH_BUFFER", 0x78070003, 0x0),
    ("3DSTATE_CLEAR_PARAMS", 0x78040001, 0x0),
    ("3DSTATE_CC_STATE_POINTERS", 0x780e0000, 0x0),
    ("3DSTATE_VIEWPORT_STATE_POINTERS_CC", 0x78230000, 0x0),
    ("3DSTATE_SCISSOR_STATE_POINTERS", 0x780f0000, 0x0),
    ("3DSTATE_VS", 0x78100007, 0x0),
    ("3DSTATE_HS", 0x781b0007, 0x0),
    ("3DSTATE_TE", 0x781c0002, 0x0),
    ("3DSTATE_DS", 0x781d0009, 0x0),
    ("3DSTATE_STREAMOUT", 0x781e0003, 0x0),
    ("3DSTATE_GS", 0x78110008, 0x0),
    ("3DSTATE_CLIP", 0x78120002, 0x0),
    ("3DSTATE_SF", 0x78130002, 0x0),
    ("3DSTATE_RASTER", 0x78500003, 0x0),
    ("3DSTATE_SBE", 0x781f0004, 0x0),
    ("3DSTATE_WM", 0x78140000, 0x0),
    ("3DSTATE_PRIMITIVE_REPLICATION", 0x786c0004, 0x0),
    ("3DSTATE_BINDING_TABLE_POINTERS_VS", 0x78260000, 0x0),
    ("3DSTATE_BINDING_TABLE_POINTERS_HS", 0x78270000, 0x0),
    ("3DSTATE_BINDING_TABLE_POINTERS_DS", 0x78280000, 0x0),
    ("3DSTATE_BINDING_TABLE_POINTERS_GS", 0x78290000, 0x0),
    ("3DSTATE_BINDING_TABLE_POINTERS_PS", 0x782a0000, 0x0),
    ("3DSTATE_VF_STATISTICS", 0x680b0000, 0x0),
    ("3DSTATE_VF_SGVS", 0x784a0000, 0x0),
    ("3DSTATE_VF_SGVS_2", 0x78560001, 0x0),
    ("3DSTATE_VF_INSTANCING", 0x78490001, 0x0),
    ("3DSTATE_VF_TOPOLOGY", 0x784b0000, 0x0),
    ("3DSTATE_VERTEX_ELEMENTS", 0x78090003, 0xff),
    ("3DSTATE_VERTEX_BUFFERS", 0x78080007, 0xff),
    ("3DSTATE_BLEND_STATE_POINTERS", 0x78240000, 0x0),
    ("3DSTATE_PS_BLEND", 0x784d0000, 0x0),
    ("3DSTATE_PS", 0x7820000a, 0x0),
    ("3DSTATE_PS_EXTRA", 0x784f0000, 0x0),
    ("3DPRIMITIVE", 0x7b000005, 0x0),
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
