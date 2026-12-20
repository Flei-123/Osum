#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Print the bundle INFO of one apps.tab package (the only writer of generated INFO files).

usage: mkinfo.py <apps.tab> <package>
"""
import sys

ROLES = ("app", "system", "handler", "runtime")
FIELDS = ("package", "program", "version", "title", "info", "keys", "kind", "role")


def read_rows(path):
    for line in open(path, encoding="utf-8").read().splitlines():
        if line.strip() and not line.startswith("#"):
            yield line.split("|")


def row_for(path, package):
    for row in read_rows(path):
        if row[0] == package:
            return dict(zip(FIELDS, row)) if len(row) == len(FIELDS) else None
    return None


def info_text(row):
    if row["role"] not in ROLES:
        raise ValueError("%s: role '%s' is not one of %s" % (row["package"], row["role"], "|".join(ROLES)))
    return "\n".join([
        "# /apps/%s.osp/INFO -- built from tools/loader/apps.tab." % row["package"],
        "name=" + row["title"],
        "info=" + row["info"],
        "keys=" + row["keys"],
        "revision=" + row["version"].split(".")[0],
        "role=" + row["role"],
    ]) + "\n"


def main(argv):
    row = row_for(argv[0], argv[1])
    if row is None:
        print("mkinfo: %s has no complete row (%d fields) in %s" % (argv[1], len(FIELDS), argv[0]), file=sys.stderr)
        return 1
    try:
        sys.stdout.write(info_text(row))
    except ValueError as err:
        print("mkinfo: " + str(err), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
