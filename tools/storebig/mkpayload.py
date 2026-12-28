#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Write a synthetic browser tree as a USTAR archive: many small files and a few large libraries."""
import io
import os
import sys
import tarfile

DIRS_PER_TREE = 40
LARGE_FILES = 6
LARGE_SHARE = 0.6


def add(tar, name, data, mode=0o644):
    info = tarfile.TarInfo(name)
    info.size = len(data)
    info.mode = mode
    tar.addfile(info, io.BytesIO(data))


def add_dir(tar, name):
    info = tarfile.TarInfo(name)
    info.type = tarfile.DIRTYPE
    info.mode = 0o755
    tar.addfile(info)


def main():
    path, stub, mib, count = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
    total = mib << 20
    large = int(total * LARGE_SHARE) // LARGE_FILES
    small = (total - large * LARGE_FILES) // count
    block = os.urandom(1 << 20)
    with tarfile.open(path, "w", format=tarfile.USTAR_FORMAT) as tar:
        for name in ("usr", "usr/lib", "usr/lib/firefox"):
            add_dir(tar, name)
        with open(stub, "rb") as handle:
            add(tar, "usr/lib/firefox/firefox", handle.read(), 0o755)
        for d in range(DIRS_PER_TREE):
            add_dir(tar, "usr/lib/firefox/d%02d" % d)
        for i in range(count):
            add(tar, "usr/lib/firefox/d%02d/f%05d" % (i % DIRS_PER_TREE, i), (block * (small // len(block) + 1))[:small])
        for i in range(LARGE_FILES):
            add(tar, "usr/lib/firefox/lib%d.so" % i, (block * (large // len(block) + 1))[:large])
    print("payload: %d bytes, %d files" % (os.path.getsize(path), count + LARGE_FILES + 1))


if __name__ == "__main__":
    main()
