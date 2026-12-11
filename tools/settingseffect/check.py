#!/usr/bin/env python3
"""Static half of the settingseffect gate: every setting of etc/settings.schema has a reader that is really there.

usage: check.py <tree-root>            prints OK/FAIL lines and `SETEFFECT-COUNT <checked> <failed>`
"""
import os
import re
import sys

TAB_DIGEST_MARK = "tbsconf.digest()"


def read_source(root, rel):
    # latin-1 + dropped NULs: a few Firn sources hold raw NUL bytes inside string literals
    with open(os.path.join(root, rel), encoding="latin-1") as fh:
        return fh.read().replace("\x00", "")


def parse_schema(path):
    keys, cur = [], None
    for line in open(path, encoding="utf-8"):
        m = re.match(r"setting (\S+) ", line)
        if m:
            cur = {"key": m.group(1), "file": "", "field": ""}
            keys.append(cur)
        elif cur and line.strip().startswith("store"):
            parts = line.split()
            cur["file"], cur["field"] = parts[1], parts[2]
    return keys


def parse_consumers(path):
    rows = {}
    for line in open(path, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        name, live, srcs = line.rstrip("\n").split("\t")
        rows[name] = (live, srcs.split(","))
    return rows


def field_read_in(text, field, loose=False):
    if loose:
        return re.search(r"\b" + re.escape(field) + r"\b", text) is not None
    # the field starts after a quote/space/comma or after the \0 of the previous word in a key table
    return re.search(r'(["\n ,]|\\0)' + re.escape(field) + r'(=|\\0|")', text) is not None


def row_for(key, rows):
    for prefix in ("rt:", "db:"):
        if prefix + key["key"] in rows:
            return rows[prefix + key["key"]]
    return rows.get(key["file"])


def check_keys(root, keys, rows):
    bad = 0
    for k in keys:
        row = row_for(k, rows)
        if row is None:
            print("  FAIL  %s: no reader registered for %s" % (k["key"], k["file"] or "(no store)"))
            bad += 1
            continue
        texts = [read_source(root, rel) for rel in row[1]]
        needle = k["field"] if k["field"] else k["key"]
        loose = k["file"].startswith("/run/")  # runtime state, printed by the daemon: the word is enough
        if k["file"] and not any(field_read_in(t, needle, loose) for t in texts):
            print("  FAIL  %s: field %r is read by none of %s" % (k["key"], needle, ",".join(row[1])))
            bad += 1
        elif not k["file"] and not any(needle in t or k["key"].split(".")[-1] in t for t in texts):
            print("  FAIL  %s: not found in %s" % (k["key"], ",".join(row[1])))
            bad += 1
        else:
            print("  OK    %s read by %s (%s)" % (k["key"], row[1][0], row[0]))
    return bad


def check_taskbar(root):
    """Everything Settings writes into taskbar.conf must be parsed by the taskbar and noticed when it changes."""
    writer = read_source(root, "kernel/user/settings/setbuild.fi")
    reader = read_source(root, "kernel/user/taskbar/tbsconf.fi")
    loop = read_source(root, "kernel/user/taskbar.fi")
    bad = 0
    for var, field in re.findall(r'static mut (tk_\w+): \[u8; \d+\] = "(\w+)\\0', writer):
        if not re.search(r'= "' + field + r'\\0', reader):
            print("  FAIL  taskbar.conf: Settings writes %r but the taskbar does not parse it" % field)
            bad += 1
        else:
            print("  OK    taskbar.conf: %s is written by Settings and parsed by the taskbar" % field)
    if TAB_DIGEST_MARK in loop:
        print("  OK    taskbar notices every changed line of taskbar.conf (digest compare)")
    else:
        print("  FAIL  taskbar only reacts to geometry changes of taskbar.conf (align, clock, tray stay stale)")
        bad += 1
    return bad


def main(root):
    keys = parse_schema(os.path.join(root, "etc/settings.schema"))
    rows = parse_consumers(os.path.join(root, "tools/settingseffect/consumers.tsv"))
    bad = check_keys(root, keys, rows) + check_taskbar(root)
    print("SETEFFECT-COUNT %d %d" % (len(keys), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
