import argparse
import hashlib
import json
import pathlib
import shutil
import sys

ALLOWED_LICENSES = {"OFL-1.1", "Apache-2.0", "MIT"}
TTF_MAGICS = {b"\x00\x01\x00\x00", b"true"}
FACE_NAMES = ("regular", "bold")
KINDS = {"sans", "mono"}
GUEST_ROOT = "/lib/fonts"


class RejectedFont(Exception):
    pass


def sha256_of(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_face(entry, face, source):
    path = source / entry["id"] / (face + ".ttf")
    if not path.is_file():
        raise RejectedFont(f"{entry['id']}: {face}.ttf missing")
    if path.read_bytes()[:4] not in TTF_MAGICS:
        raise RejectedFont(f"{entry['id']}: {face}.ttf is not a TrueType file")
    if sha256_of(path) != entry[face + "_sha256"]:
        raise RejectedFont(f"{entry['id']}: {face}.ttf sha256 does not match the pin")
    return path


def check_entry(entry, source):
    if entry["license"] not in ALLOWED_LICENSES:
        raise RejectedFont(f"{entry['id']}: license {entry['license']} is not allowed")
    if entry["kind"] not in KINDS:
        raise RejectedFont(f"{entry['id']}: unknown kind {entry['kind']}")
    if not (source / entry["id"] / "LICENSE.txt").is_file():
        raise RejectedFont(f"{entry['id']}: LICENSE.txt missing")
    return [check_face(entry, face, source) for face in FACE_NAMES]


def index_line(entry):
    base = f"{GUEST_ROOT}/{entry['id']}"
    return f"{entry['kind']}|{entry['name']}|{base}/regular.ttf|{base}/bold.ttf"


def stage(catalog, source, out):
    lines = []
    for entry in catalog:
        faces = check_entry(entry, source)
        target = out / "lib" / "fonts" / entry["id"]
        target.mkdir(parents=True, exist_ok=True)
        for face, path in zip(FACE_NAMES, faces):
            shutil.copyfile(path, target / (face + ".ttf"))
        shutil.copyfile(source / entry["id"] / "LICENSE.txt", target / "LICENSE.txt")
        lines.append(index_line(entry))
    (out / "lib" / "fonts" / "index").write_text("\n".join(lines) + "\n")
    return lines


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("catalog", type=pathlib.Path)
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("out", type=pathlib.Path)
    args = parser.parse_args()
    try:
        lines = stage(json.loads(args.catalog.read_text()), args.source, args.out)
    except RejectedFont as err:
        print(f"rejected: {err}", file=sys.stderr)
        return 1
    print(f"staged {len(lines)} fonts")
    return 0


if __name__ == "__main__":
    sys.exit(main())
