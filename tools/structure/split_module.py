#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Splits one library module without an export block into new modules and rewrites its importers.
# usage (repo root): split_module.py FILE IMPORT_PREFIX BASE_NAME NAME0 [NAME1 ...]
# SPLIT_CAP overrides the per-module line cap (default 250).
# Module names must be globally unique by last path segment; the plan must yield exactly one module per NAME.
import json, os, re, subprocess, sys, tempfile
src, prefix, base = sys.argv[1:4]
names = sys.argv[4:]
d = os.path.dirname(src)
mod = os.path.basename(src)[:-3]
tmp = tempfile.mkdtemp(prefix='split_module.')  # plan/orig copies for the proof; removed by the caller
here = os.path.dirname(os.path.abspath(__file__))
orig = f'{tmp}/{mod}.orig.fi'
subprocess.check_call(['cp', src, orig])
plan = f'{tmp}/{mod}.json'
out = subprocess.run(['python3', 'tools/structure/split_plan.py', '--src', src, '--cap', os.environ.get('SPLIT_CAP', '250'), '--depth', '2', '--out', plan], capture_output=True, text=True).stdout
print(out.strip().splitlines()[-4:])
p = json.load(open(plan))
if len(p['modules']) != len(names):
    sys.exit(f'plan has {len(p["modules"])} modules, got {len(names)} names')
nm = {'_base': base}
for m, n in zip(p['modules'], names):
    nm[m['name']] = n
json.dump(nm, open(f'{tmp}/{mod}_names.json', 'w'))
r = subprocess.run(['python3', 'tools/structure/split_apply.py', '--src', src, '--plan', plan, '--names', f'{tmp}/{mod}_names.json', '--dir', d, '--import-prefix', prefix, '--map', f'{tmp}/{mod}.map', '--apply'], capture_output=True, text=True)
print(r.stdout[-300:], r.stderr[-300:])
newfiles = [f'{d}/{n}.fi' for n in names] + ([f'{d}/{base}.fi'] if os.path.exists(f'{d}/{base}.fi') else [])
importers = subprocess.run(['grep', '-rlE', f'^import {re.escape(prefix)}\\.{mod}\\s*$', 'kernel', 'lib'], capture_output=True, text=True).stdout.split()
importers = [i for i in importers if i != src] + [f for f in newfiles]
subprocess.check_call(['python3', os.path.join(here, 'rewrite_imports.py'), mod, prefix] + newfiles + ['--'] + importers)
subprocess.check_call(['git', 'rm', '-q', '-f', src])
print(subprocess.run(['python3', os.path.join(here, 'fnproof.py'), orig] + newfiles, capture_output=True, text=True).stdout[-300:])
left = subprocess.run(['grep', '-rn', '--include=*', '-E', f'\\b{mod}\\b', 'kernel', 'tools', 'lib', 'docs'], capture_output=True, text=True).stdout
print('REFS:', left[:1500])
