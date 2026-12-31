# SPDX-License-Identifier: GPL-2.0-only
"""Driver packages of a system stand (publish_system.py --drivers DIR).

DIR/<name>/        a signed store package (driver.inf, driver.inf.sig, modules, ...)
DIR/firmware/<f>   firmware that lives in /lib/firmware, named by a `fw=` line of a package
"""
import os
import re
import sys

MODULE_TOOLS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "module")
sys.path.insert(0, MODULE_TOOLS)
import pkgsig  # noqa: E402

NAME_OK = re.compile(r"[a-z0-9][a-z0-9_-]{0,22}")
FILE_OK = re.compile(r"[A-Za-z0-9._-]{1,59}")
# What shipped (--product) kernels trust, tools/build-kernel.sh.
SHIPPED_KEYS = os.path.join(MODULE_TOOLS, "keys.release")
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


def _values(manifest, key):
    return [line[len(key) + 1:] for line in manifest.decode("ascii").splitlines()
            if line.startswith(key + "=")]


def _firmware_names(manifest):
    return [value.split(":")[0] for value in _values(manifest, "fw")]


def _members(manifest):
    """The files the device installer takes over (kernel/user/drvinstall.fi)."""
    return ["driver.inf", "driver.inf.sig"] + _values(manifest, "module") + _values(manifest, "requires")


def line_kind(dest):
    """A package member gets a trial start on the device (`driverpkg`); shared firmware is a plain file."""
    return "driverpkg" if dest.startswith("/lib/drivers/") else "driver"


def collect(root, keys_file=SHIPPED_KEYS):
    """(device path, package, bytes) for every file the stand carries.

    A package the kernel of the stand would refuse costs the device its driver, so it ends the publishing.
    """
    keys = pkgsig.trusted_keys(keys_file)
    entries = []
    for name in sorted(os.listdir(root)):
        package = os.path.join(root, name)
        manifest = os.path.join(package, "driver.inf")
        if not os.path.isfile(manifest):
            continue
        if not NAME_OK.fullmatch(name):
            raise SystemExit("driver package name not allowed: %r" % name)
        inf, _ = pkgsig.verified_bodies(package, keys)
        members = sorted(set(_members(inf)))
        for member in members:
            entries.append(_entry("/lib/drivers/%s/%s" % (name, member), name,
                                  os.path.join(package, member)))
        for fw in _firmware_names(inf):
            shared = os.path.join(root, "firmware", fw)
            if fw not in members and os.path.isfile(shared):
                entries.append(_entry("/lib/firmware/%s" % fw, name, shared))
    if not entries:
        raise SystemExit("--drivers: no package in %s" % root)
    return entries
