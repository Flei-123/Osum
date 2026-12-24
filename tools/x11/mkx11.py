#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The store package runtime-x11: Xwayland, classic X11 client libraries and xwayland-satellite.

  mkx11.py --out <dir> --launcher <lxapp.elf> --binaries <build.sh output> [--key <k>] [--cache DIR]
"""
import argparse
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "linuxapps", "lxstore"))
sys.path.insert(0, os.path.join(HERE, "..", "foreignapps", "runtime"))
import debset
import mkdebpkgs
import mkpkgs
import mkruntime
import packsplit
import stage

NAME = "runtime-x11"
SEEDS = os.path.join(HERE, "x11.tsv")
SERVER = "usr/bin/xwayland-satellite"
CONFIG = "kind=runtime\nproc=x11rt\ncheck=/%s\nneeds=%s\n" % (SERVER, mkruntime.NAME)
FIELDS = {"name": NAME, "title": "Linux X11 support", "summary": "Xwayland and X libraries for Linux apps that need X11",
          "keys": "linux,runtime,x11,xwayland", "category": "System", "icon": "terminal", "version": "1.0.0"}


def stage_package(root, binaries, cache):
    """Everything the package ships, laid out as it lands in the guest."""
    debset.extract_set(SEEDS, root, cache)
    mkdebpkgs.keep_licenses(root, NAME)
    stage.normalize(root)
    shutil.rmtree(os.path.join(root, "lib"), ignore_errors=True)
    server = os.path.join(root, SERVER)
    os.makedirs(os.path.dirname(server), exist_ok=True)
    shutil.copy2(os.path.join(binaries, "xwayland-satellite"), server)
    licenses = os.path.join(root, mkdebpkgs.LICENSE_DIR, NAME)
    os.makedirs(licenses, exist_ok=True)
    shutil.copy(os.path.join(binaries, "LICENSE.xwayland-satellite"), licenses)


def build(args):
    work = tempfile.mkdtemp(prefix="mkx11.")
    try:
        root = os.path.join(work, "root")
        os.makedirs(root)
        stage_package(root, args.binaries, args.cache)
        tar_path = os.path.join(work, NAME + ".tar")
        mkpkgs.make_tar(root, stage.file_list(root), tar_path)
        args.limit = packsplit.DEFAULT_LIMIT
        os.makedirs(args.out, exist_ok=True)
        parts = mkpkgs.build_package(FIELDS, CONFIG, [mkruntime.NAME], tar_path, args, work, args.out)
        if args.key:
            mkpkgs.sign(args.out, args.key)
        print("mkx11: %s raw tar %d bytes, %d parts" % (NAME, os.path.getsize(tar_path), parts))
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--launcher", required=True)
    parser.add_argument("--binaries", required=True)
    parser.add_argument("--key")
    parser.add_argument("--cache", default=debset.DEFAULT_CACHE)
    args = parser.parse_args()
    args.launcher = os.path.abspath(args.launcher)
    build(args)


if __name__ == "__main__":
    main()
