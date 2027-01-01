#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage: inspect.py <image> [ino...]

Prints the allocation state of an OFS image: allocated inodes and data blocks, inodes without a name, the content of
/w/keep and the state of every inode number given. fsck does not count nameless inodes, so the gate needs this view.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "fsrobust"))
import check  # noqa: E402

mkfs = check.mkfs


def named_inodes(image):
    seen = {image.root}
    stack = [image.root]
    while stack:
        for ino, _name in image.eintraege(stack.pop()):
            if ino not in seen:
                seen.add(ino)
                if image.ig(ino, mkfs.I_TYPE) == mkfs.T_DIR:
                    stack.append(ino)
    return seen


def main(argv):
    image = check.Image_2(argv[1])
    used = [i for i in range(1, image.total_inodes() + 1) if image.ig(i, mkfs.I_TYPE)]
    named = named_inodes(image)
    blocks = sum(image.bit(b) for b in range(image.data, image.blocks))
    keep = image.finde("/w/keep")
    content = image.read_2(keep, 0, image.ig(keep, mkfs.I_SIZE)) if keep else b""
    print("inodes=%d" % len(used))
    print("blocks=%d" % blocks)
    print("nameless=%d" % len([i for i in used if i not in named]))
    print("keep=%d:%d" % (len(content), content.count(b"k")))
    for word in argv[2:]:
        print("ino%s=%s" % (word, "used" if image.ig(int(word), mkfs.I_TYPE) else "free"))


if __name__ == "__main__":
    main(sys.argv)
