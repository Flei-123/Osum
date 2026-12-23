# SPDX-License-Identifier: GPL-2.0-only
"""Download Debian packages and verify them against the pinned SHA-256 of the lock file."""
import hashlib
import os
import urllib.request

MIRROR = "https://deb.debian.org/debian/"
SUITE = "trixie"
INDEX_URL = MIRROR + "dists/%s/main/binary-amd64/Packages.xz" % SUITE
TIMEOUT_S = 120


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def download(url, dest):
    with urllib.request.urlopen(url, timeout=TIMEOUT_S) as response, open(dest + ".part", "wb") as out:
        while True:
            block = response.read(1 << 20)
            if not block:
                break
            out.write(block)
    os.replace(dest + ".part", dest)


def fetch_verified(filename, sha256, cache_dir):
    """Return the cached path of one .deb; a wrong hash is deleted and raises ValueError.

    filename is a pool path of the Debian mirror, or a full URL for packages from outside of it.
    """
    os.makedirs(cache_dir, exist_ok=True)
    path = os.path.join(cache_dir, os.path.basename(filename))
    if not os.path.exists(path):
        download(filename if "://" in filename else MIRROR + filename, path)
    actual = sha256_file(path)
    if actual != sha256:
        os.unlink(path)
        raise ValueError("%s: sha256 %s does not match the lock file (%s)" % (filename, actual, sha256))
    return path
