#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The one program list (plan.tsv) behind the images, the Store list and the gates.

Usage:
    plan.py enduser-progs <program>...   PROGS of the delivered image: Store programs out, fixed ones in
    plan.py enduser-paths <path>...      required image files without those of Store programs
    plan.py store-apps                   "<bundle> <program>" of every app the Store updates
    plan.py check-bundles <bundle>...    fails when the start menu offers more or less than the plan
"""
import collections
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

# The fifth column (start menu bundle) is only there for programs that have one.
Row = collections.namedtuple("Row", "kind state why bundle", defaults=("",))


def load_plan():
    plan = {}
    with open(os.path.join(HERE, "plan.tsv")) as handle:
        for line in handle:
            fields = line.rstrip("\n").split("\t")
            plan[fields[0]] = Row(*fields[1:])
    return plan


def from_store_only(row):
    return row.kind == "package" and row.state == "done"


def enduser_progs(plan, progs):
    kept = [p for p in progs if p not in plan or not from_store_only(plan[p])]
    fixed = [name for name, row in plan.items() if row.kind == "core" and name not in kept]
    return kept + sorted(fixed)


def enduser_paths(plan, paths):
    gone = set()
    for name, row in plan.items():
        if from_store_only(row):
            gone.add("/bin/" + name)
            gone.add("/apps/%s.osp/" % row.bundle)
            gone.add("/usr/share/appreg/%s/" % row.bundle)
    return [p for p in paths if not any(p == g or (g.endswith("/") and p.startswith(g)) for g in gone)]


def store_apps(plan):
    return sorted((row.bundle, name) for name, row in plan.items()
                  if row.bundle and (row.kind == "package" or row.state == "store"))


def role_of(bundle):
    with open(os.path.join(ROOT, "assets", "apps", bundle + ".osp", "INFO")) as handle:
        for line in handle:
            if line.startswith("role="):
                return line.split("=", 1)[1].strip()
    return "app"


def bundle_problems(plan, bundles):
    visible = {b for b in bundles if role_of(b) == "app"}
    allowed = {row.bundle for row in plan.values()
               if row.kind in ("core", "system") or (row.kind == "package" and row.state != "done")}
    fixed = {row.bundle for row in plan.values() if row.kind == "core" and row.bundle}
    extra = ["visible program not in the plan: " + b for b in sorted(visible - allowed)]
    missing = ["fixed program missing: " + b for b in sorted(fixed - visible)]
    return extra + missing


def main(argv):
    plan = load_plan()
    command, args = (argv[1], argv[2:]) if len(argv) > 1 else ("", [])
    if command == "enduser-progs":
        print(" ".join(enduser_progs(plan, args)))
        return 0
    if command == "enduser-paths":
        print(" ".join(enduser_paths(plan, args)))
        return 0
    if command == "store-apps":
        for bundle, program in store_apps(plan):
            print(bundle, program)
        return 0
    if command == "check-bundles":
        problems = bundle_problems(plan, args)
        for problem in problems:
            print("plan: " + problem, file=sys.stderr)
        return 1 if problems else 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
