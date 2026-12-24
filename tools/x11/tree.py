#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The guest tree of the x11 gate: glibc runtime, the runtime-x11 files, xterm and the probe programs.

  tree.py <out dir> --binaries <build.sh output> [--cache DIR]
"""
import argparse
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "linuxapps", "lxstore"))
sys.path.insert(0, os.path.join(HERE, "..", "foreignapps", "runtime"))
import debset
import mkruntime
import mkx11
import stage

TEST_SEEDS = os.path.join(HERE, "test.tsv")
PROBES = ("clipprobe-gtk2", "clipprobe-gtk3")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("out")
    parser.add_argument("--binaries", required=True)
    parser.add_argument("--cache", default=debset.DEFAULT_CACHE)
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    mkruntime.build_stage(args.cache, args.out)
    mkx11.stage_package(args.out, args.binaries, args.cache)
    debset.extract_set(TEST_SEEDS, args.out, args.cache)
    stage.normalize(args.out)
    shutil.rmtree(os.path.join(args.out, "lib"), ignore_errors=True)
    for name in PROBES:
        shutil.copy2(os.path.join(args.binaries, name), os.path.join(args.out, "usr/bin", name))


if __name__ == "__main__":
    main()
