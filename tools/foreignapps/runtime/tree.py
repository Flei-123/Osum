#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Unpack the shared glibc runtime plus extra Debian packages into one tree (for guest gates).

  tree.py OUT --seeds FILE [--seeds FILE ...] [--cache DIR]

The runtime part comes from the pinned lock; the packages named in the FILEs (one per line) are resolved against the same
Debian index, so they sit on the same libraries as the store runtime.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import debindex
import fetch
import mkruntime
import stage



def extra_packages(index, seed_files):
    seeds = []
    for seeds_file in seed_files:
        with open(seeds_file, encoding="utf-8") as handle:
            seeds += [line.split()[0] for line in handle if line.strip() and not line.startswith("#")]
    _, excluded = mkruntime.read_seeds()
    # A package named here is wanted even when the runtime leaves it out.
    excluded = excluded - set(seeds)
    locked = {row[0] for row in mkruntime.read_lock()}
    return [name for name in debindex.closure(index, seeds, excluded) if name not in locked]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("out")
    parser.add_argument("--seeds", required=True, action="append")
    parser.add_argument("--cache", default=os.path.join(os.path.expanduser("~"), ".cache", "osum-runtime-glibc"))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    index = mkruntime.load_index(args.cache)
    for name, _version, filename, sha, _size in mkruntime.read_lock():
        stage.extract(fetch.fetch_verified(filename, sha, args.cache), args.out)
    names = extra_packages(index, args.seeds)
    for name in names:
        entry = index[name]
        stage.extract(fetch.fetch_verified(entry["Filename"], entry["SHA256"], args.cache), args.out)
    stage.normalize(args.out)
    stage.place_loader(args.out)
    mkruntime.post.run_all(args.out)
    print("glibc tree: %d extra packages: %s" % (len(names), " ".join(names)))


if __name__ == "__main__":
    main()
