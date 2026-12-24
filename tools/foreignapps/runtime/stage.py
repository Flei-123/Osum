# SPDX-License-Identifier: GPL-2.0-only
"""Unpack .deb files into one guest-layout tree: usr-merge paths, no docs/locales, loader at /lib64."""
import os
import shutil
import subprocess

LOADER = "ld-linux-x86-64.so.2"
MULTIARCH = "x86_64-linux-gnu"
PRUNE = ("usr/share/doc", "usr/share/man", "usr/share/info", "usr/share/locale", "usr/share/lintian",
         "usr/share/bash-completion", "usr/share/zsh", "usr/share/gdb", "usr/share/pkgconfig", "usr/include",
         "usr/lib/debug", "var", "usr/share/menu", "usr/share/pixmaps/debian-logo.png")
# Debian merged /lib into /usr/lib; the guest root keeps a real /lib (musl), so everything moves under usr/.
MOVES = (("lib/" + MULTIARCH, "usr/lib/" + MULTIARCH),)


def extract(deb, stage):
    subprocess.run(["dpkg-deb", "-x", deb, stage], check=True)


def _merge(src, dst):
    """Move a tree into another one, keeping symlinks as links."""
    for name in os.listdir(src):
        s, d = os.path.join(src, name), os.path.join(dst, name)
        if os.path.isdir(s) and not os.path.islink(s):
            os.makedirs(d, exist_ok=True)
            _merge(s, d)
        else:
            os.makedirs(dst, exist_ok=True)
            if os.path.lexists(d):
                os.unlink(d)
            shutil.move(s, d)


def normalize(stage):
    for old, new in MOVES:
        src = os.path.join(stage, old)
        if os.path.isdir(src) and not os.path.islink(src):
            _merge(src, os.path.join(stage, new))
            shutil.rmtree(src)
    link_old_paths(stage)
    for rel in PRUNE:
        shutil.rmtree(os.path.join(stage, rel), ignore_errors=True)
        if os.path.isfile(os.path.join(stage, rel)):
            os.unlink(os.path.join(stage, rel))
    for lib in ("lib", "lib64"):
        path = os.path.join(stage, lib)
        if os.path.islink(path):
            os.unlink(path)


def link_old_paths(stage):
    """Debian linker scripts (libc.so) and compiler search paths keep naming the pre-usr-merge directory."""
    for old, new in MOVES:
        # A tree that takes a second set of packages is normalized again, so an existing link stays.
        if os.path.isdir(os.path.join(stage, new)) and not os.path.islink(os.path.join(stage, old)):
            path = os.path.join(stage, old)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            os.symlink(os.path.relpath(new, os.path.dirname(old)), path)


def place_loader(stage):
    """The ELF interpreter path is hard-wired to /lib64/ld-linux-x86-64.so.2: a real file there, no link chain."""
    real = os.path.realpath(os.path.join(stage, "usr/lib", MULTIARCH, LOADER))
    if not os.path.isfile(real):
        raise ValueError("loader %s missing in the staged tree" % LOADER)
    os.makedirs(os.path.join(stage, "lib64"), exist_ok=True)
    target = os.path.join(stage, "lib64", LOADER)
    if os.path.lexists(target):
        os.unlink(target)
    shutil.copy2(real, target)


def file_list(stage):
    """Relative paths of files and symlinks, sorted (the tar order)."""
    out = []
    for base, dirs, files in os.walk(stage):
        for name in dirs + files:
            path = os.path.join(base, name)
            if os.path.islink(path) or os.path.isfile(path):
                out.append(os.path.relpath(path, stage))
    return sorted(out)
