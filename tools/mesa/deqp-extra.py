#!/usr/bin/env python3
import os
import sys

MODE = "755"


def entries(source, guest_root, spec):
    known = set()
    if spec:
        with open(spec, encoding="utf-8") as handle:
            known = {line.rstrip("\n")[:-5] for line in handle if line.rstrip("\n").endswith("/@755")}
    lines = []
    seen = set()
    for directory, _, names in sorted(os.walk(source)):
        relative = os.path.relpath(directory, source)
        guest_dir = guest_root if relative == "." else guest_root + "/" + relative
        parent = guest_dir
        chain = []
        while parent not in ("/", "") and parent not in known and parent not in seen:
            chain.append(parent)
            parent = os.path.dirname(parent)
        for entry in reversed(chain):
            seen.add(entry)
            lines.append("%s/@%s" % (entry, MODE))
        for name in sorted(names):
            lines.append("%s/%s=%s@%s" % (guest_dir, name, os.path.join(directory, name), MODE))
    return lines


if __name__ == "__main__":
    print(" ".join(entries(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)))
