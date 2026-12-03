#!/usr/bin/env python3
import os
import sys

MODE = "755"


def parse(package):
    symlinks, files = {}, []
    with open(os.path.join(package, "files.tsv"), encoding="utf-8") as handle:
        for line in handle:
            fields = line.rstrip("\n").split("\t")
            if fields[0] == "l":
                symlinks[fields[1]] = os.path.normpath(os.path.join(os.path.dirname(fields[1]), fields[2]))
            else:
                files.append(fields[1])
    return symlinks, files


def known_dirs(spec):
    if not spec:
        return set()
    with open(spec, encoding="utf-8") as handle:
        return {line.rstrip("\n")[:-5] for line in handle if line.rstrip("\n").endswith("/@755")}


def directories(paths, existing):
    found = set()
    for path in paths:
        parent = os.path.dirname(path)
        while parent not in ("/", ""):
            found.add(parent)
            parent = os.path.dirname(parent)
    return sorted((d for d in found if d not in existing), key=lambda d: (d.count("/"), d))


def entries(package, spec):
    root = os.path.join(package, "root")
    symlinks, files = parse(package)
    targets = set(symlinks.values())
    mapped = {guest: guest for guest in files if guest not in targets}
    mapped.update({guest: target for guest, target in symlinks.items()})
    lines = ["%s/@%s" % (d, MODE) for d in directories(mapped, known_dirs(spec))]
    lines += ["%s=%s@%s" % (guest, root + source, MODE) for guest, source in sorted(mapped.items())]
    return lines


if __name__ == "__main__":
    print(" ".join(entries(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)))
