#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Where the module signing seeds live and which public keys a kernel trusts.

Private seeds never live in the repo. They sit in OSUM_KEY_DIR (default
/root/jarvis/secrets/osum, mode 600): dev.seed (the old, published development
key, trusted only by test-profile kernels) and release.seed (trusted by
release and universal kernels). OSUM_MODULE_SEED overrides the seed every
signing tool uses by default; release builds point it at release.seed. Trusted public keys per kernel profile
live in keys.<profile> next to this file (mkpolicy.py).

Usage:
    signkey.py seed dev|release     print the seed path of a profile
    signkey.py default-seed         print the seed path signing tools use
    signkey.py pub <seed>           print the hex public key of a seed
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_KEY_DIR = "/root/jarvis/secrets/osum"
SEED_NAMES = {"dev": "dev.seed", "release": "release.seed"}
SEED_LEN = 32


def key_dir() -> str:
    return os.environ.get("OSUM_KEY_DIR") or DEFAULT_KEY_DIR


def seed_path(kind: str) -> str:
    if kind not in SEED_NAMES:
        sys.exit("signkey: unknown seed kind %r (dev or release)" % kind)
    return os.path.join(key_dir(), SEED_NAMES[kind])


def default_seed_path() -> str:
    return os.environ.get("OSUM_MODULE_SEED") or seed_path("dev")


def read_seed(path: str) -> bytes:
    try:
        seed = open(path, "rb").read()
    except OSError as err:
        sys.exit("signkey: cannot read seed %s (%s); set OSUM_KEY_DIR or "
                 "OSUM_MODULE_SEED" % (path, err.strerror))
    if len(seed) != SEED_LEN:
        sys.exit("signkey: seed %s is %d bytes, not %d" % (path, len(seed), SEED_LEN))
    return seed


def pubkey_hex(path: str) -> str:
    from mkomod import pubkey
    return pubkey(read_seed(path)).hex()


def main(argv):
    if len(argv) == 1 and argv[0] == "default-seed":
        print(default_seed_path())
        return 0
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    cmd, arg = argv
    if cmd == "seed":
        print(seed_path(arg))
    elif cmd == "pub":
        print(pubkey_hex(arg))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.path.insert(0, HERE)
    sys.exit(main(sys.argv[1:]))
