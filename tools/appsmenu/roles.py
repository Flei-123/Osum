#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""One inventory of what every package is to the user (INFO `role=`), read from all manifest sources.

usage: roles.py check <root> | list <root>
Sources: assets/apps/*.osp/INFO, pakete/*/INFO, tools/loader/apps.tab (column 8),
tools/foreignapps/runtimes.tsv (always `runtime`), tools/appsmenu/manifestless.tsv. Shared with tools/storecat/check.py.
"""
import glob
import os
import re
import sys

ROLES = ("app", "system", "handler", "runtime")
APPS_TAB = "tools/loader/apps.tab"
APPS_TAB_FIELDS = 8
SYSCLASS = "lib/store/sysclass.fi"
HIDDEN_TABLES = ("T_DEV", "T_COMPONENT")
SYSTEM_TAB_TABLE = "T_SYSTEM_TAB"


def info_role(path):
    """Return (role or None, legacy menu= key present) of one INFO file."""
    role, legacy = None, False
    for line in open(path, encoding="utf-8"):
        if line.startswith("role="):
            role = line[5:].strip()
        if line.startswith("menu="):
            legacy = True
    return role, legacy


def add(roles, problems, name, role, source):
    if role not in ROLES:
        problems.append("%s: role '%s' is not one of %s" % (source, role, "|".join(ROLES)))
        return
    if roles.get(name, role) != role:
        problems.append("%s: role %s conflicts with %s elsewhere" % (source, role, roles[name]))
    roles[name] = role


def read_info_dirs(root, roles, problems):
    for path in sorted(glob.glob(os.path.join(root, "assets/apps/*.osp/INFO")) + glob.glob(os.path.join(root, "pakete/*/INFO"))):
        name = os.path.basename(os.path.dirname(path)).removesuffix(".osp")
        role, legacy = info_role(path)
        if legacy:
            problems.append("%s: legacy key menu= (replaced by role=)" % os.path.relpath(path, root))
        if role is None:
            problems.append("%s: no role= field" % os.path.relpath(path, root))
            continue
        add(roles, problems, name, role, os.path.relpath(path, root))


def read_apps_tab(root, roles, problems):
    for line in open(os.path.join(root, APPS_TAB), encoding="utf-8").read().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        row = line.split("|")
        if len(row) != APPS_TAB_FIELDS:
            problems.append("%s: row %s has %d fields, needs %d (role is the last)" % (APPS_TAB, row[0], len(row), APPS_TAB_FIELDS))
            continue
        add(roles, problems, row[0], row[7], "%s row %s" % (APPS_TAB, row[0]))


def read_runtimes(root, roles, problems):
    path = os.path.join(root, "tools/foreignapps/runtimes.tsv")
    for line in open(path, encoding="utf-8").read().splitlines():
        if line.strip() and not line.startswith("#"):
            add(roles, problems, line.split("\t")[0], "runtime", "runtimes.tsv")


def read_manifestless(root, roles, problems):
    path = os.path.join(root, "tools/appsmenu/manifestless.tsv")
    for line in open(path, encoding="utf-8").read().splitlines():
        if line.strip() and not line.startswith("#"):
            name, role = line.split("\t")[:2]
            add(roles, problems, name, role, "manifestless.tsv")


def read_roles(root):
    roles, problems = {}, []
    read_info_dirs(root, roles, problems)
    read_apps_tab(root, roles, problems)
    read_runtimes(root, roles, problems)
    read_manifestless(root, roles, problems)
    return roles, problems


def sysclass_table(root, table):
    text = open(os.path.join(root, SYSCLASS), encoding="utf-8").read()
    match = re.search(r'static mut %s: \[u8; \d+\] = "(.*)\\0"' % table, text)
    return {n for n in match.group(1).split("\\n") if n} if match else set()


def sysclass_hidden(root):
    return set().union(*(sysclass_table(root, t) for t in HIDDEN_TABLES))


def sysclass_system_tab(root):
    return sysclass_table(root, SYSTEM_TAB_TABLE)


def sysclass_known(root):
    tables = ("T_ESSENTIAL", "T_OPTIONAL", "T_DEV", "T_COMPONENT", SYSTEM_TAB_TABLE)
    return set().union(*(sysclass_table(root, t) for t in tables))


def store_mismatches(root, roles):
    """Names whose role contradicts the Store tables: handler/runtime must be hidden, system must be classified."""
    hidden, known = sysclass_hidden(root), sysclass_known(root)
    bad = []
    for name, role in sorted(roles.items()):
        if role in ("handler", "runtime") and name not in hidden:
            bad.append("%s: role %s but lib/store/sysclass.fi does not hide it from the Store app grid" % (name, role))
        if role == "system" and name not in known:
            bad.append("%s: role system but lib/store/sysclass.fi does not classify it" % name)
    return bad


def not_in_catalog(root, roles):
    """Names the Store catalog must not offer in the app grid: handler/runtime and every system part that is no optional extra."""
    optional = sysclass_table(root, "T_OPTIONAL")
    return {n: "role " + r for n, r in roles.items() if r in ("handler", "runtime") or (r == "system" and n not in optional)}


def main(argv):
    command, root = argv[0], argv[1]
    roles, problems = read_roles(root)
    if command == "list":
        for name in sorted(roles):
            print("%s\t%s" % (name, roles[name]))
        return 0
    problems += store_mismatches(root, roles)
    for p in problems:
        print(p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
