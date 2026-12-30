#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage: verify.py <image> <expectation> ...

Checks the volume structure, then each expectation:
    gone:<path>            the name no longer exists
    size:<path>=<bytes>    the file has this size
    text:<path>=<string>   the file starts with this text
"""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "fsrobust"))
import check  # noqa: E402


def unmet(image, expectation):
    kind, rest = expectation.split(":", 1)
    path, _, value = rest.partition("=")
    inode = image.finde(path)
    if kind == "gone":
        return "%s still exists" % path if inode else ""
    if not inode:
        return "%s is missing" % path
    size = image.ig(inode, check.mkfs.I_SIZE)
    if kind == "size":
        return "" if size == int(value) else "%s has %d bytes, not %s" % (path, size, value)
    found = image.read_2(inode, 0, min(size, len(value))).decode("latin-1")
    return "" if found == value else "%s holds %r, not %r" % (path, found, value)


def main(argv):
    image = check.Image_2(argv[1])
    findings, _ = check.struktur(image)
    findings += [message for message in (unmet(image, e) for e in argv[2:]) if message]
    print("; ".join(findings) if findings else "clean")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
