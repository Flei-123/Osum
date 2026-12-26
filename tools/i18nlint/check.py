#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "..")
root = os.path.abspath(root)

tables = {}
for lang in sorted(os.listdir(os.path.join(root, "locale"))):
    p = os.path.join(root, "locale", lang, "messages")
    if not os.path.isfile(p):
        continue
    keys = set()
    for ln in open(p, encoding="utf-8", errors="replace"):
        if ln.startswith("#") or "=" not in ln:
            continue
        keys.add(ln.split("=", 1)[0].strip())
    tables[lang] = keys

prefixes = set()
for ks in tables.values():
    for k in ks:
        if "." in k:
            prefixes.add(k.split(".", 1)[0])

allow = set()
for ln in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "allow.txt")):
    if ln.strip() and not ln.startswith("#"):
        allow.add(ln.strip())
extra_prefixes = set(a[1:] for a in allow if a.startswith("@"))
allow = set(a for a in allow if not a.startswith("@"))

prefixes |= extra_prefixes
lit = re.compile(r'"([a-z][a-z0-9_]*(?:\.[a-z0-9_]+)+)\\0')
used = {}
for base in ("kernel", "lib", "module", "pkg"):
    for dp, dn, fn in os.walk(os.path.join(root, base)):
        for f in fn:
            if not f.endswith(".fi"):
                continue
            path = os.path.join(dp, f)
            txt = open(path, encoding="latin1").read()
            for m in lit.finditer(txt):
                key = m.group(1)
                if key.split(".", 1)[0] in prefixes and key not in allow:
                    used.setdefault(key, path[len(root) + 1:])

bad = 0
for key, path in sorted(used.items()):
    miss = [l for l, ks in tables.items() if key not in ks]
    if miss:
        bad += 1
        print("FAIL  %s (%s) missing in: %s" % (key, path, ",".join(miss)))
allk = set().union(*tables.values()) if tables else set()
for l, ks in tables.items():
    for k in sorted(allk - ks):
        bad += 1
        print("FAIL  %s missing in locale/%s (present in another language)" % (k, l))

# The start menu shows `<bundle>.title` / `<bundle>.info` from the catalogue; without them the English INFO text leaks
# into the German UI.
apps_dir = os.path.join(root, "assets", "apps")
for bundle in sorted(os.listdir(apps_dir)) if os.path.isdir(apps_dir) else []:
    if not bundle.endswith(".osp"):
        continue
    for suffix in ("title", "info"):
        key = "%s.%s" % (bundle[:-4], suffix)
        miss = [l for l, ks in tables.items() if key not in ks]
        if miss:
            bad += 1
            print("FAIL  start menu text %s missing in: %s" % (key, ",".join(miss)))

msgsrc = open(os.path.join(root, "kernel/user/msg.fi"), encoding="latin1").read()
def const(name):
    m = re.search(r"^const %s: u64 = (\d+)" % name, msgsrc, re.M)
    return int(m.group(1)) if m else 0
SLOTS, FILE_MAX, VPOOL, KEYW = const("SLOTS"), const("FILE_MAX"), const("VPOOL"), const("KEYW")
texts = 0
for lang in tables:
    p = os.path.join(root, "locale", lang, "messages")
    n = len(tables[lang]); size = os.path.getsize(p)
    if SLOTS and n * 100 > SLOTS * 95:
        bad += 1; print("FAIL  locale/%s has %d keys, msg.fi SLOTS=%d (need 5 %% headroom)" % (lang, n, SLOTS))
    if FILE_MAX and size * 100 > FILE_MAX * 95:
        bad += 1; print("FAIL  locale/%s is %d bytes, msg.fi FILE_MAX=%d (need 5 %% headroom)" % (lang, size, FILE_MAX))
    for ln in open(p, encoding="utf-8", errors="replace"):
        if ln.startswith("#") or "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        if KEYW and len(k.strip().encode()) >= KEYW:
            bad += 1; print("FAIL  locale/%s key %s too long for KEYW=%d" % (lang, k.strip(), KEYW))
        texts += len(v.strip().encode()) + 1
# Switching through every language can at worst leave each one's texts in the pool of a running program.
if not VPOOL or texts * 100 > VPOOL * 95:
    bad += 1; print("FAIL  the texts of all languages need %d bytes, msg.fi VPOOL=%d (need 5 %% headroom)" % (texts, VPOOL))
print("i18nlint capacity: SLOTS=%d FILE_MAX=%d, keys %s" % (SLOTS, FILE_MAX, ",".join("%s=%d" % (l, len(k)) for l, k in tables.items())))
print("i18nlint: %d keys used in source, %d table keys, languages %s, %d problem(s)" % (
    len(used), len(allk), ",".join(tables), bad))
sys.exit(1 if bad else 0)
