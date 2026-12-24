#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage: durable.py <image> <serial-log>

Every /load/k<N> the load generator (kernel/user/fsstall.fi) reported as flushed
before the kill must exist in the mounted image with exactly what it wrote.
"""

import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "fsrobust"))
import check  # noqa: E402

# Same size and pattern as KEEP_BYTES and keep_file() in fsstall.fi.
SIZE = 65536
# The newline keeps a line torn by the kill out.
REPORT = re.compile(rb"fsstall: kept (\d+)\r?\n")


def expected(k):
    return bytes((k * 131 + i * 7) & 255 for i in range(SIZE))


def problems(image, kept):
    for k in kept:
        ino = image.finde("/load/k%d" % k)
        if not ino:
            yield "k%d is missing" % k
        elif image.ig(ino, check.mkfs.I_SIZE) != SIZE:
            yield "k%d has %d bytes" % (k, image.ig(ino, check.mkfs.I_SIZE))
        elif image.read_2(ino, 0, SIZE) != expected(k):
            yield "k%d has wrong content" % k


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    with open(argv[2], "rb") as log:
        kept = [int(m) for m in REPORT.findall(log.read())]
    lost = list(problems(check.Image_2(argv[1]), kept))
    print("durable: reported=%d lost=%d" % (len(kept), len(lost)))
    for line in lost[:5]:
        print("  LOST " + line)
    # Nothing reported would mean nothing was tested.
    return 1 if lost or not kept else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
