# SPDX-License-Identifier: GPL-2.0-only
"""Every kernel function that touches the shared socket bounce page must hold the scratch lock.

The page behind `inet.bounce(state)` is ONE page for the whole machine. A receive that parked a
download chunk in it and was interleaved with another task's send (a TLS record of the remote agent)
handed that record to the downloading program (HP WLAN, 20.12.2026). The rule: the function that
takes the page's address also takes `mmlock.scratch_lock`.
"""
import os
import re
import subprocess
import sys

USES_BOUNCE = re.compile(r"\b(?:inet|inetcard)\.bounce\(")
TAKES_LOCK = re.compile(r"\bscratch_lock\(")
FN_START = re.compile(r"^(?:export\s+)?fn\s+(\w+)", re.M)
ACCESSOR_NAME = "bounce"


def source_files(root):
    listing = subprocess.check_output(["git", "-C", root, "ls-files", "kernel"], text=True)
    return [f for f in listing.split() if f.endswith(".fi")]


def split_functions(text):
    starts = [(m.start(), m.group(1)) for m in FN_START.finditer(text)]
    for index, (begin, name) in enumerate(starts):
        end = starts[index + 1][0] if index + 1 < len(starts) else len(text)
        yield name, text[begin:end]


def scan_file(root, rel):
    with open(os.path.join(root, rel), "r", encoding="utf-8", errors="ignore") as handle:
        text = handle.read()
    hits = []
    for name, body in split_functions(text):
        if name == ACCESSOR_NAME:
            continue
        if USES_BOUNCE.search(body) and not TAKES_LOCK.search(body):
            hits.append("%s: fn %s takes the shared bounce page without scratch_lock" % (rel, name))
    return hits


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    hits = [hit for rel in source_files(root) for hit in scan_file(root, rel)]
    for hit in hits:
        print(hit)
    print("%d unlocked bounce users" % len(hits))
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
