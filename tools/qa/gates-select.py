#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import fnmatch, os, sys

# `python3 -I` drops the script folder from the path; the sibling module has to be found anyway.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appscope

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
LEVELS = {"quick": {"quick"}, "full": {"quick", "full"}, "nightly": {"quick", "full", "nightly"}}
FALLBACK = ["kernel", "userland"]
WATCHED = ("kernel/", "lib/", "vendor/", "etc/", "assets/", "tools/build-kernel.sh", "tools/config", "test.sh")
ALWAYS = "*"
IGNORED = ("docs/", "reports/", "pruef/")
# A mandatory smoke repeats (part of) a full gate; when the full gate runs anyway the smoke adds only time.
REPEATED_BY = {"smoke-desktop": "desktop", "smoke-k15": "k15", "smoke-ps2": "ps2hid"}


def runner_commands():
    path = os.path.join(ROOT, "tools", "qa", "runners.tsv")
    if not os.path.exists(path):
        return {}
    return dict(ln.split("\t")[:2] for ln in open(path, encoding="utf-8").read().splitlines()[1:] if "\t" in ln)


class AppScope:
    """A broad glob selects a VM gate for an app-only file only when the gate names a program the file reaches."""

    def __init__(self, tree):
        self.tree = tree
        self.importers = None
        self.commands = runner_commands()
        self.texts = {}

    def keeps(self, gate, needs, matched, path):
        if "qemu" not in needs or not set(matched) <= appscope.BROAD_GLOBS:
            return True
        if not (path.startswith(appscope.USER_DIR) and path.endswith(".fi")):
            return True
        if self.importers is None:
            self.importers = appscope.import_graph(self.tree)
        if gate not in self.texts:
            self.texts[gate] = appscope.gate_text(self.tree, gate, self.commands.get(gate, ""))
        return appscope.mentions(self.texts[gate], appscope.affected_programs(self.importers, path))


def main():
    a = sys.argv[1:]
    level = a[a.index("--level") + 1] if "--level" in a else "full"
    man = a[a.index("--manifest") + 1] if "--manifest" in a else os.path.join(ROOT, "tools", "qa", "gates.tsv")
    explain = "--explain" in a
    if level not in LEVELS:
        sys.exit("level must be quick|full|nightly")
    rows = [ln.split("\t") for ln in open(man, encoding="utf-8").read().splitlines()[1:] if ln.strip()]
    gates = {r[0]: (r[1], r[3].split(",")) for r in rows}
    needs = {r[0]: r[2].split(",") for r in rows}
    scope = AppScope(os.getcwd())
    changed = [ln.strip() for ln in sys.stdin if ln.strip()]
    picked, why = {}, {}
    if level == "nightly":
        for g in gates:
            picked[g] = True
            why[g] = "nightly = all"
    else:
        want = LEVELS[level]
        unmapped = []
        for f in changed:
            if f.startswith(IGNORED) or f.endswith(".md"):
                continue
            hit = False
            for g, (tier, globs) in gates.items():
                if globs == [ALWAYS]:
                    continue
                matched = [p for p in globs if fnmatch.fnmatch(f, p)]
                if matched:
                    hit = True
                    if not scope.keeps(g, needs[g], matched, f):
                        continue
                    if tier in want and g not in picked:
                        picked[g] = True
                        why[g] = f
            if not hit and f.startswith(WATCHED):
                unmapped.append(f)
        if any(not f.startswith(IGNORED) and not f.endswith(".md") for f in changed):
            for g, (tier, globs) in gates.items():
                if globs == [ALWAYS] and tier in want and g not in picked:
                    picked[g] = True
                    why[g] = "mandatory smoke"
        if unmapped:
            print("# unmapped paths (add them to tools/qa/gen-manifest.py AREAS): " + ", ".join(unmapped[:8]) +
                  (" ..." if len(unmapped) > 8 else ""), file=sys.stderr)
            for g in FALLBACK:
                if g in gates and g not in picked:
                    picked[g] = True
                    why[g] = "fallback for unmapped path"
    for small, big in REPEATED_BY.items():
        if big in picked:
            picked.pop(small, None)
    for g in sorted(picked):
        print(g)
        if explain:
            print(f"# {g}: {gates[g][0]} <- {why[g]}", file=sys.stderr)


if __name__ == "__main__":
    main()
