# SPDX-License-Identifier: GPL-2.0-only
"""Turn a foreign file into an install plan: metadata, rights, runtime needs, conflicts."""
import hashlib
import os
import re

import fa_appimage
import fa_deb
import fa_desktop
import fa_runtime
import fa_safe

SKIP_PREFIXES = ("usr/share/man", "usr/share/info", "usr/include", "var/lib/dpkg", "var/cache")
APP_ROOT = "opt/foreign"  # AppImages are relocated here, one folder per app
NAME_RE = re.compile(r"[^a-z0-9._+-]")
PROC_NAME_MAX = 8
DEFAULT_ICON_KEY = "run"  # registry icon until raster/svg icons are converted to symbols
TRUST_UNSIGNED = "unsigned"  # stage 1: every locally converted package
SESSION_ENV = ["XDG_SESSION_TYPE=wayland"]  # toolkits (Chromium ozone "auto", GTK) pick their backend from it


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def app_name(raw):
    name = NAME_RE.sub("-", raw.lower()).strip("-.")
    if not name:
        raise ValueError("cannot derive an app name from %r" % raw)
    return name


def detect_kind(path):
    with open(path, "rb") as handle:
        head = handle.read(16)
    if head.startswith(fa_deb.AR_MAGIC):
        return "deb"
    if head.startswith(fa_appimage.ELF_MAGIC) and head[8:11] == fa_appimage.TYPE2_MAGIC:
        return "appimage"
    raise ValueError("unrecognized file (not a .deb and not an AppImage type 2): %s" % path)


def read_desktop(stage, app=""):
    """The menu entry of the app: under usr/share/applications, else at the tree root (AppImage).

    Packages ship helper entries too (URL handlers with NoDisplay=true); those only win when
    nothing visible exists. Among visible entries the one that runs <app> is preferred."""
    for base in (os.path.join(stage, "usr/share/applications"), stage):
        if not os.path.isdir(base):
            continue
        entries = []
        for fname in sorted(os.listdir(base)):
            if fname.endswith(".desktop"):
                with open(os.path.join(base, fname), encoding="utf-8", errors="replace") as handle:
                    entries.append(fa_desktop.parse(handle.read()))
        if entries:
            return fa_desktop.pick(entries, app)
    return {}


def program_path(command, stage):
    prog = command.split()[0] if command else ""
    if prog.startswith("/"):
        return prog.lstrip("/")
    for prefix in ("usr/bin", "usr/games", "bin", "opt"):
        if os.path.lexists(os.path.join(stage, prefix, prog)):
            return "%s/%s" % (prefix, prog)
    return "usr/bin/%s" % prog


def conflicts_for(files, installed_files):
    owned = set(installed_files)
    return sorted(f for f in files if f in owned)


def inspect(path, stage, runtimes=None, installed_files=(), installed_names=()):
    if runtimes is None:
        runtimes = fa_runtime.load()
    kind = detect_kind(path)
    plan = {"kind": kind, "source": os.path.basename(path), "sha256": sha256_file(path), "trust": TRUST_UNSIGNED,
            "blocked": [], "warnings": [], "rights": []}
    if kind == "deb":
        _inspect_deb(path, stage, runtimes, plan)
    else:
        _inspect_appimage(path, stage, runtimes, plan)
    plan["files"] = fa_safe.tree_files(stage)
    plan["installed_bytes"] = sum(os.path.getsize(os.path.join(stage, f)) for f in plan["files"] if not os.path.islink(os.path.join(stage, f)))
    plan["conflicts"] = conflicts_for(plan["files"], installed_files)
    if plan["conflicts"]:
        plan["blocked"].append("%d file(s) already owned by another app, first: /%s" % (len(plan["conflicts"]), plan["conflicts"][0]))
    if plan["name"] in set(installed_names):
        plan["blocked"].append("an app named '%s' is already installed" % plan["name"])
    plan["ok"] = not plan["blocked"]
    return plan


def _desktop_fields(plan, stage, entry, fallback_title, command_root):
    command = fa_desktop.exec_command(entry)
    plan["title"] = entry.get("Name") or fallback_title
    plan["summary"] = entry.get("Comment") or entry.get("GenericName") or plan["title"]
    plan["category"] = fa_desktop.category(entry)
    plan["mimes"] = fa_desktop.mime_types(entry)
    plan["command"] = command
    plan["program"] = program_path(command, stage) if command_root is None else command_root
    icon = fa_desktop.find_icon(stage, entry.get("Icon", ""))
    plan["icon_file"] = icon
    if not os.path.lexists(os.path.join(stage, plan["program"])):
        plan["blocked"].append("program /%s not found in the package" % plan["program"])


def _inspect_deb(path, stage, runtimes, plan):
    deb = fa_deb.Deb(path)
    ctl = deb.control
    plan["name"] = app_name(ctl.get("Package", os.path.basename(path)))
    plan["version"] = ctl.get("Version", "0")
    arch = ctl.get("Architecture", "")
    if arch not in fa_deb.ARCH_OK:
        plan["blocked"].append("architecture %s is not supported (need amd64 or all)" % arch)
    fa_safe.extract_tar(deb.tar(), stage, SKIP_PREFIXES)
    needed, unmet = fa_runtime.resolve(deb.depends(), runtimes)
    plan["runtimes"] = needed
    for dep in unmet:
        plan["blocked"].append("dependency not provided by any runtime: %s" % dep)
    for rt in needed:
        if runtimes[rt]["state"] != "available":
            plan["warnings"].append("runtime %s is %s, not installed on this system" % (rt, runtimes[rt]["state"]))
    if deb.scripts:
        plan["warnings"].append("maintainer scripts are not run: %s" % ", ".join(deb.scripts))
    entry = read_desktop(stage, plan["name"])
    if not entry:
        plan["blocked"].append("no .desktop entry: nothing to put in the start menu")
        entry = {}
    _desktop_fields(plan, stage, entry, plan["name"], None)
    plan["env"] = SESSION_ENV + (["GDK_BACKEND=wayland"] if "libgtk-3-0" in str(ctl.get("Depends", "")) else [])


def _inspect_appimage(path, stage, runtimes, plan):
    root = os.path.join(stage, APP_ROOT, "tmp")
    fa_appimage.extract(path, root)
    entry = read_desktop(root)
    if not entry:
        plan["blocked"].append("no .desktop entry at the AppImage root")
    plan["name"] = app_name(entry.get("Name") or os.path.splitext(os.path.basename(path))[0])
    final = os.path.join(stage, APP_ROOT, plan["name"])
    os.rename(root, final)
    plan["version"] = entry.get("X-AppImage-Version", "1")
    plan["runtimes"] = [fa_runtime.APPIMAGE_RUNTIME]
    plan["warnings"].append("runtime %s is %s, not installed on this system" % (
        fa_runtime.APPIMAGE_RUNTIME, runtimes[fa_runtime.APPIMAGE_RUNTIME]["state"]))
    _desktop_fields(plan, stage, entry, plan["name"], "%s/%s/AppRun" % (APP_ROOT, plan["name"]))
    plan["env"] = list(SESSION_ENV)
