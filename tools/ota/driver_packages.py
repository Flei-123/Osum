# SPDX-License-Identifier: GPL-2.0-only
"""Driver packages of a system stand (publish_system.py --drivers DIR).

DIR/<name>/        a signed store package (driver.inf, driver.inf.sig, modules, ...)
DIR/firmware/<f>   firmware that lives in /lib/firmware, named by a `fw=` line of a package
"""
import os
import re

NAME_OK = re.compile(r"[a-z0-9][a-z0-9_-]{0,22}")
FILE_OK = re.compile(r"[A-Za-z0-9._-]{1,59}")
PATH_MAX = 60  # the device reads the path field into 60 bytes


def _read(path):
    with open(path, "rb") as f:
        raw = f.read()
    if not raw:
        raise SystemExit("driver package file is empty: %s" % path)
    return raw


def _entry(dest, package, path):
    if len(dest) >= PATH_MAX or not FILE_OK.fullmatch(os.path.basename(dest)):
        raise SystemExit("driver path not allowed: %r" % dest)
    return dest, package, _read(path)


def _firmware_names(manifest):
    return [line[3:].split(":")[0] for line in manifest.decode("ascii").splitlines()
            if line.startswith("fw=")]


def collect(root):
    """(device path, package, bytes) for every file the stand carries."""
    entries = []
    for name in sorted(os.listdir(root)):
        package = os.path.join(root, name)
        manifest = os.path.join(package, "driver.inf")
        if not os.path.isfile(manifest):
            continue
        if not NAME_OK.fullmatch(name):
            raise SystemExit("driver package name not allowed: %r" % name)
        members = sorted(os.listdir(package))
        for member in members:
            entries.append(_entry("/lib/drivers/%s/%s" % (name, member), name,
                                  os.path.join(package, member)))
        for fw in _firmware_names(_read(manifest)):
            shared = os.path.join(root, "firmware", fw)
            if fw not in members and os.path.isfile(shared):
                entries.append(_entry("/lib/firmware/%s" % fw, name, shared))
    if not entries:
        raise SystemExit("--drivers: no package in %s" % root)
    return entries
