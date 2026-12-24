#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build the runtime-glibc-debian13 store package (opk + payload parts) from pinned Debian 13 packages.

  mkruntime.py lock  [--cache DIR]                       resolve seeds.tsv against the trixie index, write the lock file
  mkruntime.py build --out DIR --launcher FILE [--cache DIR] [--key KEY]
"""
import argparse
import lzma
import os
import shutil
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tools", "linuxapps", "lxstore"))
sys.path.insert(0, os.path.join(ROOT, "tools", "linuxapps"))
sys.path.insert(0, os.path.join(ROOT, "tools", "lib"))
import debindex
import fetch
import mkpkgs
import packsplit
import post
import stage

NAME = "runtime-glibc-debian13"
LOCK = os.path.join(HERE, NAME + ".lock")
SEEDS = os.path.join(HERE, "seeds.tsv")
CONFIG = "kind=runtime\nproc=glibcrt\ncheck=/lib64/%s\n" % stage.LOADER  # check= is the file lxapp tests for presence
FIELDS = {"name": NAME, "title": "Linux glibc runtime", "summary": "Debian 13 glibc, GTK 3 and fonts for foreign Linux apps",
          "keys": "linux,runtime,glibc,debian", "category": "System", "icon": "terminal", "version": "1.0.3"}


def read_seeds(path=SEEDS):
    seeds, excluded = [], set()
    for line in open(path, encoding="utf-8"):
        if line.strip() and not line.startswith("#"):
            kind, name = line.split()[:2]
            if kind == "seed":
                seeds.append(name)
            else:
                excluded.add(name)
    # An exclusion silently wins in the closure, which once shipped a runtime without the daemon its seed names.
    both = sorted(excluded.intersection(seeds))
    if both:
        raise ValueError("seeds.tsv lists packages as seed and exclude: %s" % ", ".join(both))
    return seeds, excluded


def load_index(cache):
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, "Packages.xz")
    if not os.path.exists(path):
        fetch.download(fetch.INDEX_URL, path)
    with lzma.open(path, "rt", encoding="utf-8") as handle:
        return debindex.parse_index(handle.read())


def write_lock(cache):
    seeds, excluded = read_seeds()
    index = load_index(cache)
    lines = ["# %s: pinned Debian %s packages (name, version, pool file, sha256, installed KiB). Rebuild with mkruntime.py lock." % (NAME, fetch.SUITE)]
    for name in debindex.closure(index, seeds, excluded):
        f = index[name]
        lines.append("\t".join((name, f["Version"], f["Filename"], f["SHA256"], f.get("Installed-Size", "0"))))
    with open(LOCK, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")
    print("lock: %d packages -> %s" % (len(lines) - 1, LOCK))


def read_lock(path=LOCK):
    rows = [l.rstrip("\n").split("\t") for l in open(path, encoding="utf-8") if l.strip() and not l.startswith("#")]
    if not rows:
        raise SystemExit("mkruntime: empty lock file " + path)
    return rows


def build_stage(cache, root):
    for name, _version, filename, sha, _size in read_lock():
        stage.extract(fetch.fetch_verified(filename, sha, cache), root)
    stage.normalize(root)
    stage.place_loader(root)
    post.run_all(root)


def build(args):
    work = tempfile.mkdtemp(prefix="mkruntime.")
    try:
        root = os.path.join(work, "root")
        os.makedirs(root)
        build_stage(args.cache, root)
        tar_path = os.path.join(work, NAME + ".tar")
        mkpkgs.make_tar(root, stage.file_list(root), tar_path)
        opts = types.SimpleNamespace(launcher=os.path.abspath(args.launcher), limit=packsplit.DEFAULT_LIMIT)
        os.makedirs(args.out, exist_ok=True)
        parts = mkpkgs.build_package(FIELDS, CONFIG, [], tar_path, opts, work, args.out)
        if args.key:
            mkpkgs.sign(args.out, args.key)
        print("runtime: %s raw tar %d bytes, %d parts" % (NAME, os.path.getsize(tar_path), parts))
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("command", choices=("lock", "build"))
    parser.add_argument("--cache", default=os.path.join(os.path.expanduser("~"), ".cache", "osum-runtime-glibc"))
    parser.add_argument("--out")
    parser.add_argument("--launcher")
    parser.add_argument("--key")
    args = parser.parse_args()
    if args.command == "lock":
        write_lock(args.cache)
    elif not args.out or not args.launcher:
        parser.error("build needs --out and --launcher")
    else:
        build(args)


if __name__ == "__main__":
    main()
