# SPDX-License-Identifier: GPL-2.0-only
"""AppImage type 2: ELF runtime followed by a squashfs image."""
import os
import struct
import subprocess

ELF_MAGIC = b"\x7fELF"
TYPE2_MAGIC_AT = 8
TYPE2_MAGIC = b"AI\x02"
SQUASHFS_MAGIC = b"hsqs"
ELF64_SHOFF, ELF64_SHENTSIZE, ELF64_SHNUM = 0x28, 0x3A, 0x3C


class AppImageError(Exception):
    pass


def squashfs_offset(blob):
    """The runtime ends where its section header table ends (the type 2 convention)."""
    if not blob.startswith(ELF_MAGIC):
        raise AppImageError("not an ELF file; AppImage type 1 (ISO9660) is not supported")
    if blob[TYPE2_MAGIC_AT:TYPE2_MAGIC_AT + 3] != TYPE2_MAGIC:
        raise AppImageError("no AppImage type 2 marker (bytes 8..10 must be 'AI\\x02')")
    if blob[4] != 2:
        raise AppImageError("only 64-bit AppImages are supported")
    shoff = struct.unpack_from("<Q", blob, ELF64_SHOFF)[0]
    shentsize, shnum = struct.unpack_from("<HH", blob, ELF64_SHENTSIZE)
    offset = shoff + shentsize * shnum
    if blob[offset:offset + 4] != SQUASHFS_MAGIC:
        raise AppImageError("no squashfs image at offset %d" % offset)
    return offset


def extract(path, dest):
    with open(path, "rb") as handle:
        offset = squashfs_offset(handle.read())
    os.makedirs(os.path.dirname(dest), exist_ok=True)  # unsquashfs creates only the last component
    run = subprocess.run(["unsquashfs", "-no-progress", "-quiet", "-o", str(offset), "-f", "-d", dest, path],
                         capture_output=True, text=True)
    if run.returncode != 0:
        raise AppImageError("unsquashfs failed: %s" % run.stderr.strip()[:200])
