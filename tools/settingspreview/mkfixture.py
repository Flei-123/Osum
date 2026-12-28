#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Materialise an mkfs argument list as a directory tree.

    mkfixture.py <root-dir> < args.txt

One argument per line, the grammar of tools/mkfsfi/mkfs.sh (the same lines tools/design/audit.sh gives it):
  /dir/                    a directory
  /path=<host file>[@0644] a file copied from the host
  /path@/target            a link on the image (skipped here: the guest never needs it for a picture)
Product names ({{PRODUCT}} ...) are filled in as mkfs does. Host paths are relative to the repository root (the caller runs from there).
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "brand"))
import brandrender


def target_path(root, image_path):
    rel = image_path.lstrip("/")
    full = os.path.normpath(os.path.join(root, rel))
    if not full.startswith(root + os.sep) and full != root:
        raise SystemExit("mkfixture: path escapes the root: %s" % image_path)
    return full


def split_mode(src):
    head, sep, tail = src.rpartition("@")
    if sep and tail.isdigit():
        return head
    return src


def materialise(root, line):
    if line.endswith("/") and "=" not in line:
        os.makedirs(target_path(root, line), exist_ok=True)
        return
    if "=" not in line:
        return
    dst, src = line.split("=", 1)
    full = target_path(root, dst)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    host = split_mode(src)
    with open(host, "rb") as source, open(full, "wb") as copy:
        copy.write(brandrender.render_for_image(source.read(), host))


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    root = os.path.abspath(sys.argv[1])
    os.makedirs(root, exist_ok=True)
    for raw in sys.stdin:
        line = raw.rstrip("\n")
        if line:
            materialise(root, line)


if __name__ == "__main__":
    main()
