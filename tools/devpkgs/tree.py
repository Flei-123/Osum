# SPDX-License-Identifier: GPL-2.0-only
"""The guest file tree of one package: unpacking, pruning and what maintainer scripts would have done."""
import os
import shutil
import subprocess

# The guest keeps a real /bin and /lib of its own, so everything Debian has there moves below usr/.
USR_MERGE = ("bin", "sbin", "lib", "lib64")
PRUNE = ("usr/share/doc", "usr/share/man", "usr/share/info", "usr/share/locale", "usr/share/lintian",
         "usr/share/bash-completion", "usr/share/zsh", "usr/share/gdb", "usr/share/bug", "usr/share/menu",
         "usr/lib/debug", "usr/lib/systemd", "var", "etc/init.d", "etc/cron.d", "etc/cron.daily")
# Owned by the base system: a package must never overwrite or, on removal, delete them.
RESERVED = ("usr/bin/env",)
CA_DIR = "usr/share/ca-certificates"
CA_BUNDLE = "etc/ssl/certs/ca-certificates.crt"
MARKER_DIR = "usr/share/devpkgs"


def extract(deb, stage):
    subprocess.run(["dpkg-deb", "-x", deb, stage], check=True)


def _move_below_usr(stage, name):
    source = os.path.join(stage, name)
    if os.path.islink(source):
        os.unlink(source)
        return
    if not os.path.isdir(source):
        return
    target = os.path.join(stage, "usr", name)
    subprocess.run(["cp", "-a", "--remove-destination", source + "/.", _made(target)], check=True)
    shutil.rmtree(source)


def _made(path):
    os.makedirs(path, exist_ok=True)
    return path


def _remove(path):
    if os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path)
    elif os.path.lexists(path):
        os.unlink(path)


def normalize(stage):
    for name in USR_MERGE:
        _move_below_usr(stage, name)
    for rel in PRUNE + RESERVED:
        _remove(os.path.join(stage, rel))


def write_file(stage, rel, text, mode=0o644):
    path = os.path.join(stage, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    _remove(path)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    os.chmod(path, mode)


def link(stage, rel, target):
    path = os.path.join(stage, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    _remove(path)
    os.symlink(target, path)


def ca_certificates(stage):
    """update-ca-certificates, plus the default file OpenSSL (and so python) reads."""
    certs = []
    for base, _dirs, files in os.walk(os.path.join(stage, CA_DIR)):
        certs += [os.path.join(base, f) for f in files if f.endswith(".crt")]
    if not certs:
        raise SystemExit("devpkgs: no CA certificates below " + CA_DIR)
    bundle = "".join(open(path, encoding="ascii", errors="strict").read().rstrip("\n") + "\n" for path in sorted(certs))
    write_file(stage, CA_BUNDLE, bundle)
    link(stage, "usr/lib/ssl/cert.pem", "/" + CA_BUNDLE)


def files(stage):
    """Files and symlinks, relative and sorted (the tar order)."""
    out = []
    for base, dirs, names in os.walk(stage):
        for name in dirs + names:
            path = os.path.join(base, name)
            if os.path.islink(path) or os.path.isfile(path):
                out.append(os.path.relpath(path, stage))
    return sorted(out)
