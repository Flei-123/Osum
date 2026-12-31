#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Re-sign driver packages for a key rotation, to ship them with the system update.

    resign.py <out> <package-dir>... [--seed FILE] [--accept FILE]

For every package (driver.inf, driver.inf.sig, *.omod) a complete copy signed with
--seed (default: the release seed) is written to <out>/<name>/ (publish_system.py --drivers <out>).
A package is taken only if every signature verifies against a key of --accept
(default: keys.transition), so a tampered package is never blessed with the new key.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkomod  # noqa: E402
import pkgsig  # noqa: E402
import signkey  # noqa: E402


def resigned_files(package, keys, seed):
    """Returns {file name: new content} for one package."""
    inf, bodies = pkgsig.verified_bodies(package, keys)
    files = {"driver.inf": inf, "driver.inf.sig": mkomod.ed25519_sign(seed, inf)}
    for module, body in bodies.items():
        files[module] = body + mkomod.ed25519_sign(seed, body)
    return files


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out")
    ap.add_argument("packages", nargs="+")
    ap.add_argument("--seed")
    ap.add_argument("--accept", default=os.path.join(HERE, "keys.transition"))
    args = ap.parse_args(argv)
    seed = signkey.read_seed(args.seed or signkey.seed_path("release"))
    keys = pkgsig.trusted_keys(args.accept)
    # Everything is checked and signed before the first file is written: no half-rotated set.
    plan = {}
    for package in args.packages:
        name = os.path.basename(os.path.normpath(package))
        for leaf, content in resigned_files(package, keys, seed).items():
            plan[os.path.join(args.out, name, leaf)] = content
    for dest, content in plan.items():
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "wb") as f:
            f.write(content)
    print("resign: %d packages, %d files" % (len(args.packages), len(plan)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
