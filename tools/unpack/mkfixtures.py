#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Fixture builders for tools/unpack/run.sh: a payload tree, hostile debs and byte-level mutants.

  mkfixtures.py tree <dir>                         payload with big/sparse/small/empty files, links, nested dirs
  mkfixtures.py evildeb <out.deb>                  deb whose data tar writes ../evil and an absolute path
  mkfixtures.py flip <in> <out> <offset>           copy with one byte changed
  mkfixtures.py cut <in> <out> <percent>           copy cut to a percentage of its size
  mkfixtures.py poke <in> <out> <offset> <hex>     copy with bytes overwritten
  mkfixtures.py prefix <in> <out> <bytes>          copy with junk bytes in front (AppImage runtime stand-in)
"""
import io
import os
import random
import sys
import tarfile


def build_tree(root):
    rng = random.Random(7)  # fixed seed: the fixture is the same on every run
    files = {
        "usr/bin/big": rng.randbytes(300000),
        "usr/share/sparse.bin": b"\0" * 70000 + rng.randbytes(5000) + b"\0" * 200000,
        "usr/share/x/y/empty": b"",
    }
    for i in range(1, 8):
        files["usr/share/x/f%d.txt" % i] = ("small file %d %s\n" % (i, " ".join(str(n) for n in range(i * 13)))).encode()
    for rel, data in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(data)
    os.makedirs(os.path.join(root, "empty"), exist_ok=True)
    os.chmod(os.path.join(root, "usr/bin/big"), 0o755)
    os.chmod(os.path.join(root, "usr/share/x/f3.txt"), 0o600)
    os.symlink("../bin/big", os.path.join(root, "usr/share/x/link"))


def ar_member(name, data):
    head = ("%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name, 0, 0, 0, "100644", len(data))).encode()
    return head + data + (b"\n" if len(data) % 2 else b"")


def evil_deb(out):
    tar_bytes = io.BytesIO()
    with tarfile.open(fileobj=tar_bytes, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for name in ("./ok.txt", "../evil", "/abs-evil"):
            info = tarfile.TarInfo(name)
            info.size = 4
            tar.addfile(info, io.BytesIO(b"evil"))
    control = io.BytesIO()
    with tarfile.open(fileobj=control, mode="w") as tar:
        info = tarfile.TarInfo("./control")
        body = b"Package: evil\nVersion: 1\n"
        info.size = len(body)
        tar.addfile(info, io.BytesIO(body))
    with open(out, "wb") as handle:
        handle.write(b"!<arch>\n" + ar_member("debian-binary", b"2.0\n") + ar_member("control.tar", control.getvalue()) + ar_member("data.tar", tar_bytes.getvalue()))


def main(argv):
    cmd = argv[1]
    if cmd == "tree":
        build_tree(argv[2])
    elif cmd == "evildeb":
        evil_deb(argv[2])
    else:
        data = bytearray(open(argv[2], "rb").read())
        if cmd == "flip":
            data[int(argv[4])] ^= 0x55
        elif cmd == "cut":
            data = data[: len(data) * int(argv[4]) // 100]
        elif cmd == "poke":
            raw = bytes.fromhex(argv[5])
            data[int(argv[4]) : int(argv[4]) + len(raw)] = raw
        elif cmd == "prefix":
            data = bytearray(b"\x7fELF-runtime-stand-in".ljust(int(argv[4]), b"\0")) + data
        else:
            raise SystemExit("unknown command " + cmd)
        open(argv[3], "wb").write(data)


if __name__ == "__main__":
    main(sys.argv)
