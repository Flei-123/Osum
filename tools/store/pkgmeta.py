#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""usage: pkgmeta.py <package.opk> <key>
       pkgmeta.py <package.opk> --info-version
       pkgmeta.py <package.opk> --parts <dir>

Prints the value of one meta key (name, version, build, abi ...) of a signed package, nothing
when the key is absent. Same header layout as tools/ota/publish.py meta_aus_opk.
--info-version prints `version=` of the INFO file inside the package: the kernel decides from it
whether a package replaces an image bundle (kernel/user/opk/opkimage.fi supersede).
--parts prints the payload part files of a split package found in <dir>, verified against its
manifest; it fails when one is missing or differs."""
import hashlib
import os
import struct
import sys

MAGIC = b"OPKG0001"
HEADER_BYTES = 64
META_LEN_AT = 8
PART_MANIFESTS = ("lx.manifest", "xfx.manifest")


def read_meta(path):
    with open(path, "rb") as package:
        header = package.read(HEADER_BYTES)
        if header[:len(MAGIC)] != MAGIC:
            raise SystemExit("pkgmeta: %s is not an OPKG file" % path)
        meta_len = int.from_bytes(header[META_LEN_AT:META_LEN_AT + 8], "little")
        return package.read(meta_len).decode("utf-8", "replace")


def read_member(path, member):
    """Bytes of one file of the package archive (entries: type, mode, name length, name, size, data)."""
    with open(path, "rb") as package:
        raw = package.read()
    meta_len = int.from_bytes(raw[META_LEN_AT:META_LEN_AT + 8], "little")
    at = HEADER_BYTES + meta_len
    while at < len(raw):
        kind = chr(raw[at])
        name_len = struct.unpack_from("<HH", raw, at + 1)[1]
        at += 5
        name = raw[at:at + name_len].decode("utf-8")
        at += name_len
        size = struct.unpack_from("<Q", raw, at)[0]
        at += 8
        if kind == "f" and name == member:
            return raw[at:at + size]
        at += size
    return b""


def meta_value(meta, key):
    prefix = key + "="
    for line in meta.split("\n"):
        if line.startswith(prefix):
            return line[len(prefix):].strip()
    return ""


def listed_parts(path):
    """(index, size, sha256) of every payload part the package manifest names; empty when self-contained."""
    for member in PART_MANIFESTS:
        lines = read_member(path, member).decode("utf-8", "replace").split("\n")
        parts = [line.split()[1:4] for line in lines if line.startswith("part ")]
        if parts:
            return parts
    return []


def checked_parts(path, directory):
    """Part files of the package inside directory, verified: a feed must never pair a package with foreign parts."""
    name = meta_value(read_meta(path), "name")
    files = []
    for index, size, digest in listed_parts(path):
        part = os.path.join(directory, "%s.tar.part%s" % (name, index))
        if not os.path.isfile(part) or os.path.getsize(part) != int(size) or file_sha256(part) != digest:
            raise SystemExit("pkgmeta: %s is missing or does not match the manifest" % part)
        files.append(part)
    return files


def file_sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def main(argv):
    if len(argv) == 4 and argv[2] == "--parts":
        print("".join(part + "\n" for part in checked_parts(argv[1], argv[3])), end="")
        return
    if len(argv) != 3:
        raise SystemExit(__doc__)
    if argv[2] == "--info-version":
        print(meta_value(read_member(argv[1], "INFO").decode("utf-8", "replace"), "version"))
        return
    print(meta_value(read_meta(argv[1]), argv[2]))


if __name__ == "__main__":
    main(sys.argv)
