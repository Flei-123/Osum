#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import argparse
import hashlib
import json
import os
import pathlib
import re
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / ".." / "module"))
from mkomod import ed25519_sign, pubkey  # noqa: E402
import signkey  # noqa: E402
import stage  # noqa: E402

MANIFEST = "font.inf"
SIGNATURE = "font.inf.sig"
ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,30}$")
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,38}$")
KEYS = ("id", "kind", "name", "license", "regular_sha256", "bold_sha256")
MAX_MANIFEST = 1024


class BadPackage(Exception):
    pass


def manifest_text(entry):
    return "".join(f"{key}={entry[key]}\n" for key in KEYS)


def parse_manifest(data):
    if len(data) > MAX_MANIFEST:
        raise BadPackage("manifest too large")
    fields = {}
    for line in data.decode("utf-8", "strict").splitlines():
        key, sep, value = line.partition("=")
        if not sep or key not in KEYS or key in fields:
            raise BadPackage(f"bad manifest line: {line}")
        fields[key] = value
    missing = [key for key in KEYS if key not in fields]
    if missing:
        raise BadPackage("missing keys: " + ",".join(missing))
    if not ID_RE.match(fields["id"]) or not NAME_RE.match(fields["name"]):
        raise BadPackage("bad id or name")
    return fields


def build(entry, source, outdir, seed):
    stage.check_entry(entry, source)
    pkg = outdir / entry["id"]
    pkg.mkdir(parents=True, exist_ok=True)
    data = manifest_text(entry).encode()
    (pkg / MANIFEST).write_bytes(data)
    (pkg / SIGNATURE).write_bytes(ed25519_sign(seed, data))
    for face in stage.FACE_NAMES:
        shutil.copyfile(source / entry["id"] / (face + ".ttf"), pkg / (face + ".ttf"))
    shutil.copyfile(source / entry["id"] / "LICENSE.txt", pkg / "LICENSE.txt")
    return pkg


def default_pub():
    return pubkey(signkey.read_seed(signkey.default_seed_path()))


def check(pkg, pub=None):
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    data = (pkg / MANIFEST).read_bytes()
    sig = (pkg / SIGNATURE).read_bytes()
    key = Ed25519PublicKey.from_public_bytes(pub or default_pub())
    try:
        key.verify(sig, data)
    except InvalidSignature:
        raise BadPackage("signature invalid")
    fields = parse_manifest(data)
    if fields["license"] not in stage.ALLOWED_LICENSES or fields["kind"] not in stage.KINDS:
        raise BadPackage("license or kind not allowed")
    if not (pkg / "LICENSE.txt").is_file():
        raise BadPackage("LICENSE.txt missing")
    for face in stage.FACE_NAMES:
        path = pkg / (face + ".ttf")
        if not path.is_file() or path.read_bytes()[:4] not in stage.TTF_MAGICS:
            raise BadPackage(f"{face}.ttf missing or not TrueType")
        if hashlib.sha256(path.read_bytes()).hexdigest() != fields[face + "_sha256"]:
            raise BadPackage(f"{face}.ttf does not match the signed hash")
    return fields


def install(pkg, root, pub=None):
    fields = check(pkg, pub)
    target = root / "lib" / "fonts" / fields["id"]
    target.mkdir(parents=True, exist_ok=True)
    for name in ("regular.ttf", "bold.ttf", "LICENSE.txt"):
        shutil.copyfile(pkg / name, target / name)
    index = root / "lib" / "fonts" / "index"
    line = stage.index_line(fields)
    lines = index.read_text().splitlines() if index.is_file() else []
    if line not in lines:
        lines.append(line)
    index.write_text("\n".join(lines) + "\n")
    return fields["id"]


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    b = sub.add_parser("build")
    b.add_argument("catalog", type=pathlib.Path)
    b.add_argument("source", type=pathlib.Path)
    b.add_argument("outdir", type=pathlib.Path)
    b.add_argument("--seed", type=pathlib.Path, default=pathlib.Path(signkey.default_seed_path()))
    c = sub.add_parser("check")
    c.add_argument("pkg", type=pathlib.Path)
    i = sub.add_parser("install")
    i.add_argument("pkg", type=pathlib.Path)
    i.add_argument("root", type=pathlib.Path)
    args = parser.parse_args()
    try:
        if args.command == "build":
            seed = signkey.read_seed(str(args.seed))
            for entry in json.loads(args.catalog.read_text()):
                print(build(entry, args.source, args.outdir, seed))
        elif args.command == "check":
            print(check(args.pkg)["id"])
        else:
            print(install(args.pkg, args.root))
    except (BadPackage, stage.RejectedFont) as err:
        print(f"rejected: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
