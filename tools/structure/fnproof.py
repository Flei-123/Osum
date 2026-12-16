#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Proves a pure move: every top-level fn/static/const of OLD.fi appears textually unchanged in the new files
# (comments, imports and module qualifiers stripped).
# usage: fnproof.py OLD.fi NEWDIR_OR_FILES... ; compares top-level item texts old vs new (module qualifiers stripped)
import re, sys, glob
old = open(sys.argv[1], 'rb').read().decode('latin-1')
new = ''.join(open(p, 'rb').read().decode('latin-1') + '\n' for a in sys.argv[2:] for p in sorted(glob.glob(a)))
head = re.compile(r'^(?:#\[[^\n]*\]\n)*(?:pub )?(?:fn|static mut|static|const)\s+(\w+)', re.M)
def items(src):
    out = {}
    ms = list(head.finditer(src))
    for i, m in enumerate(ms):
        end = ms[i + 1].start() if i + 1 < len(ms) else len(src)
        out[m.group(1)] = src[m.start():end]
    return out
def norm(t, quals):
    t = re.sub(r'(?m)^(import|profile)[^\n]*', '', re.sub(r'//[^\n]*', '', t))
    for q in quals:
        t = re.sub(r'\b' + q + r'\.', '', t)
    t = re.sub(r'\bexport\s*\{[^}]*\}', '', t)
    return re.sub(r'\s+', ' ', t).strip()
o, n = items(old), items(new)
mods = set(re.findall(r'^import\s+[\w.]*?(\w+)\s*$', new, re.M)) | set(re.findall(r'^import\s+[\w.]*?(\w+)\s*$', old, re.M))
bad = 0
for k, v in o.items():
    if k not in n:
        print('MISSING', k); bad += 1; continue
    if norm(v, mods) != norm(n[k], mods):
        # wrappers in main are one-liners; skip silently only if body is a call to the module
        print('DIFF', k); bad += 1
for k in n:
    if k not in o: print('NEW', k)
print('items old', len(o), 'new', len(n), 'bad', bad)
