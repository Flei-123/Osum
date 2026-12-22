#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Narrows the gates of a change to one app: which programs a user-space source reaches, and which gates name them."""
import os
import re

USER_DIR = "kernel/user/"
# Globs that say "some user program" or "some kernel file" and therefore nothing about which one.
BROAD_GLOBS = frozenset({"kernel/*", "kernel/user/*", "kernel/user/*.fi", "kernel/user/*/*.fi"})
MAX_SCRIPT_BYTES = 1 << 20
IMPORT_RE = re.compile(r"^import ([A-Za-z0-9_.]+)", re.MULTILINE)


def module_of(path):
    return path[len(USER_DIR):-len(".fi")].replace("/", ".")


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read(MAX_SCRIPT_BYTES)


def import_graph(root):
    """module -> modules that import it."""
    importers = {}
    for folder, _dirs, files in os.walk(os.path.join(root, USER_DIR)):
        for name in files:
            if not name.endswith(".fi"):
                continue
            path = os.path.join(folder, name)
            module = module_of(os.path.relpath(path, root))
            for imported in IMPORT_RE.findall(read(path)):
                importers.setdefault(imported, set()).add(module)
    return importers


def affected_programs(importers, path):
    """Names of the programs a change of `path` can reach, or None when `path` is not a user-space Firn source."""
    if not (path.startswith(USER_DIR) and path.endswith(".fi")):
        return None
    seen, todo = set(), [module_of(path)]
    while todo:
        module = todo.pop()
        if module not in seen:
            seen.add(module)
            todo.extend(importers.get(module, ()))
    return {module.split(".")[0] for module in seen}


def gate_text(root, gate, command):
    """Everything the gate's own folder and runner script say; empty when neither exists."""
    paths = []
    folder = os.path.join(root, "tools", gate)
    if os.path.isdir(folder):
        paths += [os.path.join(folder, f) for f in os.listdir(folder) if os.path.isfile(os.path.join(folder, f))]
    paths += [os.path.join(root, s) for s in re.findall(r"tools/[A-Za-z0-9_./-]+\.sh", command or "")]
    return "\n".join(read(p) for p in paths if os.path.isfile(p))


def mentions(text, names):
    # WHY: an unreadable gate stays selected; narrowing must never rest on missing information.
    if not text:
        return True
    pattern = "|".join(re.escape(n) for n in sorted(names))
    return re.search(r"(?<![A-Za-z0-9_])(?:%s)(?![A-Za-z0-9_])" % pattern, text) is not None
