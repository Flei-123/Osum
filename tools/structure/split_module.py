#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Split one module file (no export block) into two or more new modules.

usage: split_module.py FILE CAP NAME0 [NAME1 ...]

Runs split_plan + split_apply, folds a trivial shared-base module into a new
`<stem>base` file, rewrites every importer under kernel/ (rewrite_importers.py),
drops the emptied original and its import lines. Prove the result with fnproof.py.
"""
import json
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def import_prefix(stem):
    hit = run("grep", "-rhE", r"^import \S+\.%s$" % stem, "kernel").split("\n")[0]
    if not hit:
        sys.exit("no importer of %s found" % stem)
    return hit.split()[1].rsplit(".", 1)[0]


def main():
    path, cap, new_names = sys.argv[1], sys.argv[2], sys.argv[3:]
    stem, folder = os.path.basename(path)[:-3], os.path.dirname(path)
    prefix = import_prefix(stem)
    work = tempfile.mkdtemp()
    plan = os.path.join(work, "plan.json")
    run("python3", os.path.join(HERE, "split_plan.py"), "--src", path, "--out", plan, "--cap", cap, "--depth", "2")
    count = len(json.load(open(plan))["modules"])
    if count != len(new_names):
        sys.exit("plan has %d modules, %d names given" % (count, len(new_names)))
    names = {"_base": stem + "base"}
    names.update({"m%02d" % i: n for i, n in enumerate(new_names)})
    names_path = os.path.join(work, "names.json")
    json.dump(names, open(names_path, "w"))
    print(run("python3", os.path.join(HERE, "split_apply.py"), "--src", path, "--plan", plan, "--names", names_path,
              "--dir", folder, "--import-prefix", prefix, "--map", os.path.join(work, "m.map"), "--apply"))
    if not os.path.exists(os.path.join(folder, names["_base"] + ".fi")):
        del names["_base"]
    json.dump(names, open(names_path, "w"))
    print(run("python3", os.path.join(HERE, "rewrite_importers.py"), stem, names_path, folder, prefix, "kernel"))
    run("git", "rm", "-q", "-f", path)
    files = subprocess.run(["grep", "-rlx", "import %s.%s" % (prefix, stem), "kernel"], capture_output=True, text=True).stdout.split()
    for f in files:
        text = open(f, encoding="latin-1", newline="").read()
        text = re.sub(r"^import %s\.%s\n" % (re.escape(prefix), stem), "", text, flags=re.M)
        open(f, "w", encoding="latin-1", newline="").write(text)


main()
