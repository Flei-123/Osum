#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""List received Osum crash reports: crashlist.py [--unseen] [--ack] [--show SIG]."""
import argparse
import glob
import json
import os

DEFAULT_ROOT = "/root/jarvis/data/crashreports"


def load_all(root):
    out = []
    for path in glob.glob(os.path.join(root, "*", "*", "meta.json")):
        try:
            with open(path) as f:
                meta = json.load(f)
        except (OSError, ValueError):
            continue
        meta["device"] = path.split(os.sep)[-3]
        out.append(meta)
    return sorted(out, key=lambda m: m.get("last_seen", ""), reverse=True)


def seen_path(root):
    return os.path.join(root, ".seen.json")


def load_seen(root):
    try:
        with open(seen_path(root)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def line(meta):
    top = meta.get("rip") or (meta.get("frames") or ["?"])[0]
    return "%s  %-12.12s %s  %-7s x%-3d %-24.24s %s  %s" % (
        meta.get("last_seen", "?"), meta["device"], meta["signature"], meta.get("kind", "?"),
        meta.get("count", 0), meta.get("model", ""), meta.get("prog") or top, meta.get("build", ""))


def show(root, sig):
    for path in glob.glob(os.path.join(root, "*", sig, "last.txt")):
        with open(path) as f:
            print(f.read())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=DEFAULT_ROOT)
    ap.add_argument("--unseen", action="store_true", help="only crashes new or repeated since --ack")
    ap.add_argument("--ack", action="store_true", help="mark everything listed as seen")
    ap.add_argument("--show", metavar="SIG", help="print the latest report of one signature")
    a = ap.parse_args()
    if a.show:
        show(a.root, a.show)
        return
    seen = load_seen(a.root)
    metas = load_all(a.root)
    if a.unseen:
        metas = [m for m in metas if seen.get(m["device"] + "/" + m["signature"], 0) < m.get("count", 0)]
    for meta in metas:
        print(line(meta))
    if a.ack:
        seen.update({m["device"] + "/" + m["signature"]: m.get("count", 0) for m in metas})
        with open(seen_path(a.root), "w") as f:
            json.dump(seen, f)


if __name__ == "__main__":
    main()
