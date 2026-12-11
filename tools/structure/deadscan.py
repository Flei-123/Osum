#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""List (and optionally delete) top-level Firn items under a directory that nothing references.

An item (fn, const, static, struct, type) is dead when its name occurs nowhere in kernel/ or lib/
(comments and strings ignored) except its own definition, its export-block entry and recursive
calls. The check runs to a fixed point, so a chain of helpers that only the dead item used goes too.

  deadscan.py kernel/ui                       list the dead items per file
  deadscan.py kernel/ui --delete              delete them and their export-block entries
  deadscan.py kernel/ui --keep A,B            never touch these names

--keep is for constants that tools compare by prefix (tools/a11y/fields.py walks every R_* of ax.fi),
a name scan cannot see that. Prove a deletion with tools/structure/disdiff.py on the kernel ELF.
"""
import argparse
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import itemgraph  # noqa: E402

IDENT = re.compile(r"[A-Za-z_]\w*")
EXPORT_BLOCK = re.compile(r"^export\s*\{(.*?)\}", re.M | re.S)
TREES = ("kernel", "lib")


def fi_files(top):
    return sorted(os.path.join(dp, f) for dp, _, fs in os.walk(top) for f in fs if f.endswith(".fi"))


def words(text):
    return collections.Counter(IDENT.findall(itemgraph.code_only(text)))


def build_items(directory):
    """One record per top-level item: file, item dict, word counts of its body, exported flag."""
    items = []
    for path in fi_files(directory):
        raw, lines = itemgraph.load(path)
        exports = " ".join(m.group(1) for m in EXPORT_BLOCK.finditer(itemgraph.code_only(raw)))
        exported = set(IDENT.findall(exports))
        for it in itemgraph.parse_items(lines):
            body = "\n".join(lines[it["start"]:it["end"]])
            items.append({"path": path, "it": it, "words": words(body), "exported": it["name"] in exported})
    return items


def find_dead(directory, keep):
    total = collections.Counter()
    for top in TREES:
        for path in fi_files(top):
            total.update(words(itemgraph.load(path)[0]))
    items = build_items(directory)
    removed = collections.Counter()
    dead = []
    changed = True
    while changed:
        changed = False
        for rec in items:
            name = rec["it"]["name"]
            if rec.get("dead") or name in keep:
                continue
            own = 1 + (1 if rec["exported"] else 0) + rec["words"][name] - 1
            if total[name] - removed[name] - own <= 0:
                rec["dead"] = True
                dead.append(rec)
                removed.update(rec["words"])
                changed = True
    return dead


def item_range(lines, it):
    """Lines of the item plus the comment block directly above it; refuse anything but item bodies."""
    start, end = it["start"], it["end"]
    for ln in lines[start + 1:end]:
        if ln and not (ln[0] in " \t}" or ln.startswith("//")):
            sys.exit("unsafe range for item %s: %r" % (it["name"], ln))
    while start > 0 and lines[start - 1].startswith("//"):
        start -= 1
    return start, end


def drop_names_from_exports(text, names):
    def rewrite(match):
        out = []
        for ln in match.group(1).split("\n"):
            toks = [t.strip() for t in ln.split(",") if t.strip()]
            kept = [t for t in toks if t not in names]
            if toks and not kept:
                continue
            indent = re.match(r"\s*", ln).group(0)
            comma = "," if ln.rstrip().endswith(",") and kept else ""
            out.append(indent + ", ".join(kept) + comma + ln[len(ln.rstrip()):] if kept else ln)
        return match.group(0).replace(match.group(1), "\n".join(out), 1)
    return EXPORT_BLOCK.sub(rewrite, text)


def delete_items(path, recs):
    raw, lines = itemgraph.load(path)
    drop = set()
    for rec in recs:
        drop.update(range(*item_range(lines, rec["it"])))
    kept, after_drop = [], False
    for i, ln in enumerate(lines):
        if i in drop:
            after_drop = True
            continue
        # a removal must not leave two blank lines where there was one separator
        if after_drop and ln == "" and kept and kept[-1] == "":
            after_drop = False
            continue
        after_drop = False
        kept.append(ln)
    text = drop_names_from_exports("\n".join(kept), {r["it"]["name"] for r in recs})
    with open(path, "wb") as fh:
        fh.write(text.encode("latin-1"))
    return len(drop)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("directory")
    ap.add_argument("--delete", action="store_true")
    ap.add_argument("--keep", default="")
    args = ap.parse_args()
    by_file = collections.defaultdict(list)
    for rec in find_dead(args.directory, set(filter(None, args.keep.split(",")))):
        by_file[rec["path"]].append(rec)
    removed = 0
    for path, recs in sorted(by_file.items()):
        names = " ".join(r["it"]["name"] for r in recs)
        if args.delete:
            removed += delete_items(path, recs)
        print("%s (%d): %s" % (path, len(recs), names))
    print("dead items: %d in %d files%s" % (sum(map(len, by_file.values())), len(by_file),
                                            ", %d lines removed" % removed if args.delete else ""))


if __name__ == "__main__":
    main()
