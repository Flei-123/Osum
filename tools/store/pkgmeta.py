#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""usage: pkgmeta.py <package.opk> <key>

Prints the value of one meta key (name, version, build, abi ...) of a signed package, nothing
when the key is absent. Same header layout as tools/ota/publish.py meta_aus_opk."""
import sys

MAGIC = b"OPKG0001"
HEADER_BYTES = 64
META_LEN_AT = 8


def read_meta(path):
    with open(path, "rb") as package:
        header = package.read(HEADER_BYTES)
        if header[:len(MAGIC)] != MAGIC:
            raise SystemExit("pkgmeta: %s is not an OPKG file" % path)
        meta_len = int.from_bytes(header[META_LEN_AT:META_LEN_AT + 8], "little")
        return package.read(meta_len).decode("utf-8", "replace")


def meta_value(meta, key):
    prefix = key + "="
    for line in meta.split("\n"):
        if line.startswith(prefix):
            return line[len(prefix):].strip()
    return ""


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    print(meta_value(read_meta(argv[1]), argv[2]))


if __name__ == "__main__":
    main(sys.argv)
