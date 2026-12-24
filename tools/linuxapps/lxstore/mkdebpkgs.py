#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Store packages of glibc desktop apps on top of runtime-glibc-debian13, from tools/linuxapps/deb-apps.tsv.

  mkdebpkgs.py --out <dir> --launcher <lxapp.elf> [--apps a,b] [--key <k>] [--cache DIR]
"""
import argparse
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "..", "foreignapps", "runtime"))
import debset
import fetch
import mkpkgs
import mkruntime
import packsplit
import stage

REGISTRY = os.path.join(HERE, "..", "deb-apps.tsv")
LICENSE_DIR = "usr/share/licenses"
LICENSE_WORDS = ("license", "licence", "notice", "attribution", "trademark", "copyright", "ofl-")
VERSION = "1.0.0"


def keep_licenses(root, name):
    """The staging drops usr/share/doc, but redistribution requires the licence texts to travel along."""
    docs = os.path.join(root, "usr/share/doc")
    for folder, _dirs, files in os.walk(docs):
        for file in files:
            path = os.path.join(folder, file)
            if any(word in file.lower() for word in LICENSE_WORDS) and not os.path.islink(path):
                target = os.path.join(root, LICENSE_DIR, name, os.path.relpath(path, docs))
                os.makedirs(os.path.dirname(target), exist_ok=True)
                shutil.copy(path, target)


def stage_app(app, root, cache):
    """source is `set:<name>` (lxstore/sets) or `deb:<sha256>:<url>` (one upstream release file)."""
    kind, _, value = app["source"].partition(":")
    if kind == "set":
        debset.extract_set(os.path.join(HERE, "sets", value + ".tsv"), root, cache)
    elif kind == "deb":
        sha, _, url = value.partition(":")
        stage.extract(fetch.fetch_verified(url, sha, cache), root)
    else:
        raise SystemExit("mkdebpkgs: %s: unknown source %r" % (app["name"], app["source"]))
    keep_licenses(root, app["name"])
    stage.normalize(root)
    # The pre-usr-merge link belongs to the runtime; removing the app must not take it away.
    shutil.rmtree(os.path.join(root, "lib"), ignore_errors=True)


def build_one(app, args, work):
    root = os.path.join(work, "root-" + app["name"])
    os.makedirs(root)
    stage_app(app, root, args.cache)
    command = os.path.join(mkpkgs.BIN_DIR, app["command"].split()[0])
    if not os.path.lexists(root + command):
        raise SystemExit("mkdebpkgs: %s: %s is not in the package" % (app["name"], command))
    tar_path = os.path.join(work, app["name"] + ".tar")
    mkpkgs.make_tar(root, stage.file_list(root), tar_path)
    shutil.rmtree(root)
    needs = [mkruntime.NAME]
    fields = dict(app, version=VERSION)
    count = mkpkgs.build_package(fields, mkpkgs.app_config(app, needs), needs, tar_path, args, work, args.out)
    print("mkdebpkgs: %-15s %3d parts %7.1f MB" % (app["name"], count, os.path.getsize(tar_path) / 1e6))
    os.unlink(tar_path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--launcher", required=True)
    parser.add_argument("--apps")
    parser.add_argument("--key")
    parser.add_argument("--cache", default=debset.DEFAULT_CACHE)
    parser.add_argument("--limit", type=int, default=packsplit.DEFAULT_LIMIT)
    args = parser.parse_args()
    args.launcher = os.path.abspath(args.launcher)
    apps = mkpkgs.read_registry(REGISTRY, mkpkgs.DEB_COLUMNS)
    if args.apps:
        apps = [a for a in apps if a["name"] in args.apps.split(",")]
    os.makedirs(args.out, exist_ok=True)
    work = tempfile.mkdtemp(prefix="mkdebpkgs.")
    try:
        for app in apps:
            build_one(app, args, work)
        if args.key:
            mkpkgs.sign(args.out, args.key)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
