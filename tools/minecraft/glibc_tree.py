#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Unpack the shared glibc runtime plus the Mesa OpenGL/EGL packages into one tree.

  glibc_tree.py OUT [--cache DIR]

The runtime part comes from the pinned lock of tools/foreignapps/runtime; the packages in gl-seeds.tsv
are resolved against the same Debian index, so they sit on the same libraries as the store runtime.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "foreignapps", "runtime"))
import debindex
import fetch
import mkruntime
import stage

SEEDS = os.path.join(HERE, "gl-seeds.tsv")


def extra_packages(index):
    with open(SEEDS, encoding="utf-8") as handle:
        seeds = [line.split()[0] for line in handle if line.strip() and not line.startswith("#")]
    _, excluded = mkruntime.read_seeds()
    locked = {row[0] for row in mkruntime.read_lock()}
    return [name for name in debindex.closure(index, seeds, excluded) if name not in locked]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("out")
    parser.add_argument("--cache", default=os.path.join(os.path.expanduser("~"), ".cache", "osum-runtime-glibc"))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    index = mkruntime.load_index(args.cache)
    for name, _version, filename, sha, _size in mkruntime.read_lock():
        stage.extract(fetch.fetch_verified(filename, sha, args.cache), args.out)
    names = extra_packages(index)
    for name in names:
        entry = index[name]
        stage.extract(fetch.fetch_verified(entry["Filename"], entry["SHA256"], args.cache), args.out)
    stage.normalize(args.out)
    stage.place_loader(args.out)
    mkruntime.post.run_all(args.out)
    print("glibc tree: %d extra packages: %s" % (len(names), " ".join(names)))


if __name__ == "__main__":
    main()
