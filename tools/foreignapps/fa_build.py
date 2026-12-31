# SPDX-License-Identifier: GPL-2.0-only
"""Emit a local app package in the same layout as Store Linux apps (lx.* files + opk)."""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "linuxapps", "lxstore"))
sys.path.insert(0, os.path.join(ROOT, "tools", "linuxapps"))
sys.path.insert(0, os.path.join(ROOT, "tools", "lib"))
import mkpkgs  # reuse tar/split/manifest/recipe helpers, do not duplicate them
import opkpfad
import opkstart
import packsplit

import fa_plan


def meta_text(plan):
    keys = ("name", "title", "summary", "category", "version")
    lines = ["%s=%s" % (k, plan[k]) for k in keys] + ["icon=%s" % fa_plan.DEFAULT_ICON_KEY]
    return "\n".join(lines + ["origin=foreign", "source=%s" % plan["kind"], "trust=%s" % plan["trust"]]) + "\n"


def origin_text(plan):
    lines = ["source=%s" % plan["kind"], "file=%s" % plan["source"], "sha256=%s" % plan["sha256"],
             "trust=%s" % plan["trust"], "runtimes=%s" % ",".join(plan["runtimes"]),
             "rights=%s" % ",".join(plan["rights"]), "installed_bytes=%d" % plan["installed_bytes"]]
    return "\n".join(lines) + "\n"


def app_config(plan):
    prog = "/" + plan["program"]
    lines = ["exec=%s" % " ".join([prog] + plan["command"].split()[1:]), "proc=%s" % os.path.basename(prog)[:fa_plan.PROC_NAME_MAX],
             "check=%s" % prog] + ["env=%s" % e for e in plan["env"]] + ["needs=%s" % r for r in plan["runtimes"]]  # needs= makes stored unpack the runtimes first
    return "\n".join(lines) + "\n"


def assoc_text(plan):
    return "".join("mime=%s\n" % m for m in plan["mimes"])


def build(plan, stage, out_dir, work):
    """Write <name>-<major>.opk plus loose payload parts into out_dir; returns the opk path."""
    if not plan["ok"]:
        raise ValueError("plan is blocked: " + "; ".join(plan["blocked"]))
    os.makedirs(out_dir, exist_ok=True)
    tar_path = os.path.join(work, plan["name"] + ".tar")
    mkpkgs.make_tar(stage, plan["files"], tar_path)
    manifest, _count = mkpkgs.split_with_manifest(tar_path, out_dir, packsplit.DEFAULT_LIMIT)
    texts = {"lx.manifest": manifest, "lx.files": mkpkgs.member_list(tar_path), "store.meta": meta_text(plan),
             "lx.app": app_config(plan), "origin.meta": origin_text(plan), "lx.assoc": assoc_text(plan),
             "start": opkstart.system_start("lxapp")}
    files = []
    for name, text in texts.items():
        mkpkgs.write(os.path.join(work, name), text)
        files.append((name, os.path.join(work, name)))
    if plan.get("icon_file"):
        icon_name = "icon" + os.path.splitext(plan["icon_file"])[1]
        shutil.copy(plan["icon_file"], os.path.join(work, icon_name))
        files.append((icon_name, os.path.join(work, icon_name)))
    keywords = dict.fromkeys([plan["name"]] + plan["title"].lower().split())  # ordered, no duplicates
    fields = dict(plan, keys=",".join(keywords))
    recipe = os.path.join(work, "pkg.rezept")
    mkpkgs.write(recipe, mkpkgs.recipe_text(fields, files, plan["runtimes"]))
    package = os.path.join(out_dir, "%s-%s.opk" % (plan["name"], plan["version"].split(".")[0].split("-")[0] or "1"))
    subprocess.run([sys.executable, "-I", opkpfad.path_2(), "bauen", recipe, "-o", package], check=True)
    return package
