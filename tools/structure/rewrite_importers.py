#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
#!/usr/bin/env python3
"""Rewrite importers after a module split: old.sym -> new.sym for moved symbols.

usage: rewrite.py OLD_MODULE NAMES_JSON MODULE_DIR IMPORT_PREFIX SEARCH_ROOT
"""
import json
import os
import re
import subprocess
import sys

old, names_path, mod_dir, prefix, root = sys.argv[1:6]
names = json.load(open(names_path))
decl = re.compile(r"^(?:fn|static mut|const)\s+([A-Za-z_]\w*)", re.M)


def read(path):
    return open(path, encoding="latin-1", newline="").read()


sym2mod = {}
for mod in names.values():
    path = os.path.join(mod_dir, mod + ".fi")
    for sym in decl.findall(read(path)):
        sym2mod.setdefault(sym, mod)

hits = subprocess.run(["grep", "-rlE", r"\b" + old + r"\.", root],
                      capture_output=True, text=True).stdout.split()
for path in hits:
    if not path.endswith(".fi"):
        continue
    src = read(path)
    used = set()

    def swap(m):
        new = sym2mod.get(m.group(1))
        if new and new != old:
            used.add(new)
            return new + "." + m.group(1)
        return m.group(0)

    out = re.sub(r"(?<![.\w])" + re.escape(old) + r"\.([A-Za-z_]\w*)", swap, src)
    if out == src:
        continue
    anchor = "import %s.%s\n" % (prefix, old)
    for mod in sorted(used):
        line = "import %s.%s\n" % (prefix, mod)
        if line not in out:
            out = out.replace(anchor, anchor + line, 1)
    open(path, "w", encoding="latin-1", newline="").write(out)
    print(path, sorted(used))
