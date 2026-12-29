#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Turn a linked kernel ELF into a compressed multiboot image that unpacks itself (boot/unpack).

    packkernel.py KERNEL.elf OUT.mb STUB.o     STUB.o = boot/unpack/main.fi, compiled

The image declares the memory of the unpacked kernel as empty load segments, so a boot loader reserves, checks and
clears exactly what it would for the plain image.
"""
import gzip
import os
import re
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
STUB_DIR = os.path.join(HERE, "..", "..", "boot", "unpack")
PAGE = 4096
PT_LOAD = 1
FLAGS_RWX = 7
LABEL_OFFSET = 256
VERSION = re.compile(rb"osum [0-9a-f]{7}[+0-9a-f]")
SYMBOLS = ("kernel_start", "kernel_end", "kdata", "KDATA_SIZE", "_boot")


def run(*cmd, cwd=None):
    return subprocess.run(cmd, check=True, cwd=cwd, stdout=subprocess.PIPE, text=True).stdout


def symbols(elf, wanted):
    found = {}
    for line in run("nm", elf).splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[2] in wanted:
            found[parts[2]] = int(parts[0], 16)
    missing = set(wanted) - set(found)
    if missing:
        raise SystemExit("packkernel: %s has no symbol %s" % (elf, ", ".join(sorted(missing))))
    return found


def flat_bytes(elf, work):
    path = os.path.join(work, "flat.bin")
    run("objcopy", "-O", "binary", elf, path)
    with open(path, "rb") as f:
        return f.read()


def link_stub(work, stub_obj, base, kernel, flat_len):
    """Flat stub image (payload last), its entry address and the first address behind its zeroed memory."""
    defs = {"KERNEL_BASE": kernel["kernel_start"], "KERNEL_ENTRY": kernel["_boot"], "FLAT_BYTES": flat_len}
    args = [part for name, value in defs.items() for part in ("--defsym", "%s=%d" % (name, value))]
    run("as", "--64", *args, "-o", "entry.o", os.path.abspath(os.path.join(STUB_DIR, "entry.s")), cwd=work)
    run("ld", "--no-warn-rwx-segments", "-m", "elf_x86_64", "-T", os.path.abspath(os.path.join(STUB_DIR, "unpack.ld")),
        "--defsym", "STUB_BASE=%d" % base, "-o", "stub.elf", "entry.o", os.path.abspath(stub_obj), cwd=work)
    run("objcopy", "-O", "binary", "-j", ".stub", "stub.elf", "stub.bin", cwd=work)
    where = symbols(os.path.join(work, "stub.elf"), ("unpack_start", "stub_end"))
    with open(os.path.join(work, "stub.bin"), "rb") as f:
        return f.read(), where["unpack_start"], where["stub_end"]


def elf32(stub, base, entry, stub_end, start, end, label):
    ehdr_size, phdr_size = 52, 32
    segments = ((start, 0, base - start), (base, len(stub), stub_end - base), (stub_end, 0, end - stub_end))
    head = b"\x7fELF" + bytes([1, 1, 1]) + bytes(9)
    head += struct.pack("<HHIIIIIHHHHHH", 2, 3, 1, entry, ehdr_size, 0, 0, ehdr_size, phdr_size, len(segments), 0, 0, 0)
    for address, in_file, in_memory in segments:
        head += struct.pack("<8I", PT_LOAD, PAGE, address, address, in_file, in_memory, FLAGS_RWX, PAGE)
    return (head.ljust(LABEL_OFFSET, b"\0") + label).ljust(PAGE, b"\0") + stub


def pack(elf, out, stub_obj):
    kernel = symbols(elf, SYMBOLS)
    base = (kernel["kdata"] + PAGE - 1) & -PAGE
    with tempfile.TemporaryDirectory() as work:
        flat = flat_bytes(elf, work)
        if kernel["kernel_start"] + len(flat) > base:
            raise SystemExit("packkernel: the unpacked kernel would overwrite the unpacker")
        with open(os.path.join(work, "payload.gz"), "wb") as f:
            f.write(gzip.compress(flat, 9, mtime=0))
        stub, entry, stub_end = link_stub(work, stub_obj, base, kernel, len(flat))
    if stub_end > kernel["kdata"] + kernel["KDATA_SIZE"]:
        raise SystemExit("packkernel: the unpacker (%d bytes) does not fit into kdata" % (stub_end - base))
    version = VERSION.search(flat)      # tools/ota/publish_system.py reads the commit from the file
    label = version.group() if version else b""
    with open(out, "wb") as f:
        f.write(elf32(stub, base, entry, stub_end, kernel["kernel_start"], kernel["kernel_end"], label))
    print("packkernel: %d -> %d bytes" % (len(flat), os.path.getsize(out)))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    pack(*sys.argv[1:])
