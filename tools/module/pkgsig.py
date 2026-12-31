# SPDX-License-Identifier: GPL-2.0-only
"""Signatures of a driver package (driver.inf, driver.inf.sig, *.omod) against a tools/module/keys.* file."""
import glob
import os

import mkomod


def trusted_keys(path):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    with open(path) as f:
        lines = [line.strip() for line in f]
    return [Ed25519PublicKey.from_public_bytes(bytes.fromhex(line))
            for line in lines if line and not line.startswith("#")]


def _read(path):
    with open(path, "rb") as f:
        return f.read()


def _require_signed(keys, message, signature, what):
    from cryptography.exceptions import InvalidSignature
    for key in keys:
        try:
            key.verify(signature, message)
            return
        except InvalidSignature:
            pass
    raise SystemExit("driver package: %s is not signed by an accepted key" % what)


def verified_bodies(package, keys):
    """(manifest, {module file: unsigned body}); ends the program when a signature does not verify."""
    inf = _read(os.path.join(package, "driver.inf"))
    _require_signed(keys, inf, _read(os.path.join(package, "driver.inf.sig")), package)
    bodies = {}
    for module in sorted(glob.glob(os.path.join(package, "*.omod"))):
        data = _read(module)
        body = data[:-mkomod.SIGLEN]
        _require_signed(keys, body, data[-mkomod.SIGLEN:], module)
        bodies[os.path.basename(module)] = body
    if not bodies:
        raise SystemExit("driver package: %s has no module" % package)
    return inf, bodies
