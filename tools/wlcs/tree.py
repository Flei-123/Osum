#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The guest tree of the wlcs gate: glibc runtime plus the WLCS build of build.sh.

  tree.py <out dir> --wlcs <build.sh output> [--cache DIR]
"""
import argparse
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "linuxapps", "lxstore"))
sys.path.insert(0, os.path.join(HERE, "..", "foreignapps", "runtime"))
import debset
import mkruntime
import stage


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("out")
    parser.add_argument("--wlcs", required=True)
    parser.add_argument("--cache", default=debset.DEFAULT_CACHE)
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    mkruntime.build_stage(args.cache, args.out)
    stage.normalize(args.out)
    shutil.rmtree(os.path.join(args.out, "lib"), ignore_errors=True)
    home = os.path.join(args.out, "usr/lib/wlcs")
    os.makedirs(home, exist_ok=True)
    shutil.copytree(os.path.join(args.wlcs, "lib"), home, dirs_exist_ok=True)
    for name in ("wlcs", "wayd_wlcs.so"):
        shutil.copy2(os.path.join(args.wlcs, name), os.path.join(home, name))


if __name__ == "__main__":
    main()
