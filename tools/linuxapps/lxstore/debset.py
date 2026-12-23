#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""A set of Debian packages that sits on top of runtime-glibc-debian13 (LibreOffice and friends).

  debset.py lock <seeds.tsv> [--cache DIR]     resolve the seeds against the runtime's trixie index
  debset.py stage <seeds.tsv> <root> [--cache DIR]

seeds.tsv uses the runtime's row format (`seed <pkg>`, `exclude <pkg>`); the lock sits next to it (.lock).
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "foreignapps", "runtime"))
import debindex
import fetch
import mkruntime
import post
import stage

DEFAULT_CACHE = os.path.join(os.path.expanduser("~"), ".cache", "osum-runtime-glibc")


def lock_path(seeds):
    return os.path.splitext(seeds)[0] + ".lock"


def write_lock(seeds, cache):
    wanted, excluded = mkruntime.read_seeds(seeds)
    index = mkruntime.load_index(cache)
    shipped = {row[0] for row in mkruntime.read_lock()}
    names = [n for n in debindex.closure(index, wanted, excluded | mkruntime.read_seeds()[1]) if n not in shipped]
    lines = ["# Pinned Debian %s packages on top of %s: name, version, pool file, sha256, installed KiB." % (fetch.SUITE, mkruntime.NAME)]
    for name in names:
        f = index[name]
        lines.append("\t".join((name, f["Version"], f["Filename"], f["SHA256"], f.get("Installed-Size", "0"))))
    with open(lock_path(seeds), "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")
    print("lock: %d packages -> %s" % (len(names), lock_path(seeds)))


def read_lock(seeds):
    return mkruntime.read_lock(lock_path(seeds))


def extract_set(seeds, root, cache):
    os.makedirs(root, exist_ok=True)
    for _name, _version, filename, sha, _size in read_lock(seeds):
        stage.extract(fetch.fetch_verified(filename, sha, cache), root)
    post.install_config_templates(root)


def stage_set(seeds, root, cache):
    # No mime/schema cache rebuild: a cache built from the set alone would replace the runtime's complete one.
    extract_set(seeds, root, cache)
    stage.normalize(root)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("command", choices=("lock", "stage"))
    parser.add_argument("seeds")
    parser.add_argument("root", nargs="?")
    parser.add_argument("--cache", default=DEFAULT_CACHE)
    args = parser.parse_args()
    if args.command == "lock":
        write_lock(args.seeds, args.cache)
    elif not args.root:
        parser.error("stage needs a target root")
    else:
        stage_set(args.seeds, args.root, args.cache)


if __name__ == "__main__":
    main()
