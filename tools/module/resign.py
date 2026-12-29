#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Re-sign driver packages for a key rotation, as an overlay for the system update.

    resign.py <overlay-out> <package-dir>... [--seed FILE] [--accept FILE]

For every package (driver.inf, driver.inf.sig, *.omod) a complete copy signed with
--seed (default: the release seed) is written to <overlay-out>/lib/drivers/<name>/.
A package is taken only if every signature verifies against a key of --accept
(default: keys.transition), so a tampered package is never blessed with the new key.
"""
import argparse
import glob
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkomod  # noqa: E402
import signkey  # noqa: E402

# publish_system.py refuses longer absolute overlay paths.
OVERLAY_PATH_MAX = 60


def trusted_keys(path):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    with open(path) as f:
        lines = [line.strip() for line in f]
    return [Ed25519PublicKey.from_public_bytes(bytes.fromhex(line))
            for line in lines if line and not line.startswith("#")]


def read(path):
    with open(path, "rb") as f:
        return f.read()


def require_signed(keys, message, signature, what):
    from cryptography.exceptions import InvalidSignature
    for key in keys:
        try:
            key.verify(signature, message)
            return
        except InvalidSignature:
            pass
    sys.exit("resign: %s is not signed by an accepted key" % what)


def resigned_files(package, keys, seed):
    """Returns {file name: new content} for one package."""
    inf = read(os.path.join(package, "driver.inf"))
    require_signed(keys, inf, read(os.path.join(package, "driver.inf.sig")), package)
    files = {"driver.inf": inf, "driver.inf.sig": mkomod.ed25519_sign(seed, inf)}
    modules = sorted(glob.glob(os.path.join(package, "*.omod")))
    if not modules:
        sys.exit("resign: %s has no module" % package)
    for module in modules:
        data = read(module)
        body = data[:-mkomod.SIGLEN]
        require_signed(keys, body, data[-mkomod.SIGLEN:], module)
        files[os.path.basename(module)] = body + mkomod.ed25519_sign(seed, body)
    return files


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out")
    ap.add_argument("packages", nargs="+")
    ap.add_argument("--seed")
    ap.add_argument("--accept", default=os.path.join(HERE, "keys.transition"))
    args = ap.parse_args(argv)
    seed = signkey.read_seed(args.seed or signkey.seed_path("release"))
    keys = trusted_keys(args.accept)
    # Everything is checked and signed before the first file is written: no half-rotated overlay.
    plan = {}
    for package in args.packages:
        name = os.path.basename(os.path.normpath(package))
        for leaf, content in resigned_files(package, keys, seed).items():
            target = "/lib/drivers/%s/%s" % (name, leaf)
            if len(target) > OVERLAY_PATH_MAX:
                sys.exit("resign: overlay path too long: %s" % target)
            plan[target] = content
    for target, content in plan.items():
        dest = args.out + target
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "wb") as f:
            f.write(content)
    print("resign: %d packages, %d files" % (len(args.packages), len(plan)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
