#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build the developer command line packages of the Store (opk + payload parts).

  mkdevpkgs.py lock  [--cache DIR]                  resolve seeds.tsv against the trixie index, write devpkgs.lock
  mkdevpkgs.py build --out DIR --launcher FILE [--cache DIR] [--key KEY] [--only NAME,NAME]
"""
import argparse
import os
import shutil
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
for sub in (("linuxapps", "lxstore"), ("linuxapps",), ("lib",)):
    sys.path.append(os.path.join(ROOT, "tools", *sub))
import registry
import setup
import tree
import fetch
import mkpkgs
import packsplit

VERSION = "1.0.0"
META = types.SimpleNamespace(name=registry.META, title="Developer tools",
                             summary="Git, SSH, Python, C/C++ and Node.js in one install")


def needs_of(name, names):
    """The packages `stored` must unpack before `name` (opk installs the same list as deps)."""
    if name == registry.META:
        return [registry.RUNTIME] + names
    if name == names[0]:
        return [registry.RUNTIME]
    return [registry.RUNTIME, names[0]]


def config_text(name, needs):
    lines = ["kind=runtime", "proc=%s" % name.replace("-", "")[:mkpkgs.PROC_NAME_MAX],
             "check=/%s/%s" % (tree.MARKER_DIR, name)]
    return "\n".join(lines + ["needs=%s" % n for n in needs]) + "\n"


def stage_package(name, pinned, cache, work):
    stage = os.path.join(work, "root-" + name)
    os.makedirs(stage)
    for row in pinned:
        tree.extract(fetch.fetch_verified(row.filename, row.sha256, cache), stage)
    tree.normalize(stage)
    setup.run(name, stage, cache, {row.deb: row.version for row in pinned})
    tree.check_loadable(stage)
    listing = "".join("%s %s\n" % (row.deb, row.version) for row in pinned)
    tree.write_file(stage, "%s/%s" % (tree.MARKER_DIR, name), listing or VERSION + "\n")
    return stage


def build_one(package, names, rows, args, work):
    stage = stage_package(package.name, [r for r in rows if r.package == package.name], args.cache, work)
    tar_path = os.path.join(work, package.name + ".tar")
    mkpkgs.make_tar(stage, tree.files(stage), tar_path)
    shutil.rmtree(stage)
    needs = needs_of(package.name, names)
    fields = {"name": package.name, "title": package.title, "summary": package.summary, "category": "System",
              "icon": "terminal", "version": VERSION, "role": "runtime",
              "keys": "developer,terminal," + package.name.replace("-", ",")}
    count = mkpkgs.build_package(fields, config_text(package.name, needs), needs, tar_path, args, work, args.out)
    size = os.path.getsize(tar_path)
    os.unlink(tar_path)
    print("devpkgs: %-11s %3d parts %6.1f MB" % (package.name, count, size / 1e6))


def build(args):
    packages, _excluded = registry.read_registry()
    names = [p.name for p in packages]
    rows = registry.read_lock()
    wanted = args.only.split(",") if args.only else names + [registry.META]
    os.makedirs(args.out, exist_ok=True)
    args.launcher = os.path.abspath(args.launcher)
    work = tempfile.mkdtemp(prefix="devpkgs.")
    try:
        for package in packages + [META]:
            if package.name in wanted:
                build_one(package, names, rows, args, work)
        if args.key:
            mkpkgs.sign(args.out, args.key)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("lock", "build"))
    parser.add_argument("--out")
    parser.add_argument("--launcher")
    parser.add_argument("--cache", default=os.path.expanduser("~/.cache/osum-devpkgs"))
    parser.add_argument("--key")
    parser.add_argument("--only")
    parser.add_argument("--limit", type=int, default=packsplit.DEFAULT_LIMIT)
    args = parser.parse_args()
    if args.command == "lock":
        registry.write_lock(args.cache)
    elif args.out and args.launcher:
        build(args)
    else:
        parser.error("build needs --out and --launcher")


if __name__ == "__main__":
    main()
