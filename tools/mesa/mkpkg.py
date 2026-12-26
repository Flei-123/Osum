#!/usr/bin/env python3
import argparse
import os
import shutil
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))
LXSTORE = os.path.join(HERE, "..", "linuxapps", "lxstore")
sys.path.insert(0, LXSTORE)
import mkpkgs

PACKAGE = "mesa"
CONFIG = "kind=runtime\nproc=mesa\ncheck=/usr/lib/libgallium-%s.so\n"
FIELDS = {
    "name": PACKAGE,
    "title": "Mesa",
    "summary": "GPU libraries for Linux apps (Mesa %s: Intel, virtio-gpu, software)",
    "keys": "linux,mesa,gpu,intel,vulkan,virgl",
    "category": "System",
    "icon": "terminal",
}


def package_files(package_dir):
    with open(os.path.join(package_dir, "files.tsv"), encoding="utf-8") as handle:
        return [line.split("\t")[1].lstrip("/") for line in handle]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("package_dir")
    parser.add_argument("--launcher", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--limit", type=int, default=mkpkgs.packsplit.DEFAULT_LIMIT)
    args = parser.parse_args()
    fields = dict(FIELDS, version=args.version, summary=FIELDS["summary"] % args.version)
    build_args = types.SimpleNamespace(launcher=os.path.abspath(args.launcher), limit=args.limit)
    os.makedirs(args.out, exist_ok=True)
    work = tempfile.mkdtemp(prefix="mesapkg.")
    try:
        tar_path = os.path.join(work, PACKAGE + ".tar")
        mkpkgs.make_tar(os.path.join(args.package_dir, "root"), package_files(args.package_dir), tar_path)
        parts = mkpkgs.build_package(fields, CONFIG % args.version, [mkpkgs.RUNTIME], tar_path, build_args, work, args.out)
        print("mesapkg: %s %d parts" % (PACKAGE, parts))
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
