#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Puts the old behaviour back into a copy of the tree (counter-proof of tools/settingslive).
import os
import sys

MUTATIONS = [
    # theme files written by the program itself instead of through settingsd
    ("kernel/user/confstore.fi", "if !actcli.open() {\n        return write_whole(path, n)",
     "if true {\n        return write_whole(path, n)"),
    ("kernel/user/confstore.fi", "return send(key, value)", "return actcli.R_NOBUS"),
    # the icon layer is an opaque window again
    ("kernel/user/deskicons.fi", "fuiapp.see_through(fuiscene.handle())", ""),
    # the desktop never notices another picture
    ("kernel/user/desktop.fi", "&& deskwall.changed() {", "&& false {"),
]


def main(tree):
    for name, old, new in MUTATIONS:
        path = os.path.join(tree, name)
        with open(path) as handle:
            text = handle.read()
        if text.count(old) != 1:
            sys.exit("mutate: expected exactly one %r in %s" % (old, name))
        with open(path, "w") as handle:
            handle.write(text.replace(old, new))


if __name__ == "__main__":
    main(sys.argv[1])
