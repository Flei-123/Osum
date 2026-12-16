#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Rewrites `OLDMOD.sym` references to the new owner module and fixes the import lines.
# usage: rewrite_imports.py OLDMOD IMPORT_PREFIX NEWFILE... -- TARGET...
# Rewrites `OLDMOD.sym` to `<newmod>.sym` in the targets and fixes the import lines.
import re, sys
old, prefix = sys.argv[1], sys.argv[2]
sep = sys.argv.index('--')
newfiles, targets = sys.argv[3:sep], sys.argv[sep + 1:]
owner = {}
for f in newfiles:
    mod = f.rsplit('/', 1)[-1][:-3]
    src = open(f, 'rb').read().decode('latin-1')
    for m in re.finditer(r'^(?:pub )?(?:fn|static mut|static|const)\s+(\w+)', src, re.M):
        owner[m.group(1)] = mod
for t in targets:
    s = open(t, 'rb').read().decode('latin-1')
    used = set()
    def sub(m):
        mod = owner.get(m.group(1))
        if mod is None:
            print('UNKNOWN', t, m.group(1)); return m.group(0)
        used.add(mod); return mod + '.' + m.group(1)
    s2 = re.sub(r'\b' + old + r'\.(\w+)', sub, s)
    imp = re.compile(r'^import\s+' + re.escape(prefix) + r'\.' + old + r'\s*$', re.M)
    if used and imp.search(s2):
        lines = ''.join('import %s.%s\n' % (prefix, u) for u in sorted(used))
        s2 = imp.sub(lambda m: lines.rstrip('\n'), s2, count=1)
    elif imp.search(s2):
        s2 = imp.sub('', s2, count=1)
    open(t, 'wb').write(s2.encode('latin-1'))
    print(t, sorted(used))
