#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Source gate over controls.tbl: every Settings control has a store path that works for a normal account and a
# consumer, schema and file reach updated devices, and no page writes a settingsd file itself. Each rule has a
# counter-proof: a doctored copy of the sources must turn red.
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLE = "tools/settingslive/controls.tbl"
SETIDS = "kernel/user/settings/setids.fi"
SCHEMA = "etc/settings.schema"
THTOKENS = "kernel/user/uitheme/thtokens.fi"
THAPPLY = "kernel/user/uitheme/thapply.fi"
GLOGIN = "kernel/user/glogin.fi"
IMAGE = "tools/usbimg/build.sh"
OVERLAYS = ("tools/ota/overlay-assets.txt", "tools/ota/overlay-extras.txt")
# Files under etc/ that belong to the device once installed: an update must not overwrite them.
DEVICE_OWNED = {"/etc/orientbus/policy", "/etc/store.conf", "/etc/hotkeys.conf", "/etc/handlers.conf",
                "/etc/actions.d/jarvismini.actions"}
# Only ever lowered: a new control may not be added as a gap.
MAX_OPEN = 22
CLASSES = {"key", "db", "login", "user", "live", "action", "view", "open"}


def read(path):
    return (ROOT / path).read_text(encoding="latin-1")


def table(src):
    rows = []
    for line in src[TABLE].splitlines():
        if line.strip() and not line.startswith("#"):
            ids, kind, store, consumer = [part.strip() for part in line.split(" ; ")]
            rows.append((ids.split(), kind, store, consumer))
    return rows


def schema(src):
    keys = {}
    for block in re.split(r"^(?=setting )", src[SCHEMA], flags=re.M)[1:]:
        store = re.search(r"^\s+store (\S+) (\S+)", block, re.M)
        keys[block.split()[1]] = store.groups() if store else None
    return keys


def check_ids(src):
    declared = {n for n in re.findall(r"^const (K_\w+): u64", src[SETIDS], re.M)
                if not n.endswith("_SPAN") and n != "K_COUNT"}
    listed = [i for row in table(src) for i in row[0]]
    out = ["%s has no row in controls.tbl" % n for n in sorted(declared - set(listed))]
    out += ["%s is listed but not declared" % n for n in sorted(set(listed) - declared)]
    out += ["%s is listed twice" % n for n in sorted({i for i in listed if listed.count(i) > 1})]
    return out


def check_stores(src):
    keys, out = schema(src), []
    for ids, kind, store, consumer in table(src):
        if kind not in CLASSES:
            out.append("%s: unknown class %s" % (ids[0], kind))
        for key in store.split(",") if kind in ("key", "db") else []:
            if key not in keys:
                out.append("%s: no schema key %s" % (ids[0], key))
            elif (keys[key] is not None) != (kind == "key"):
                out.append("%s: schema key %s does not fit class %s" % (ids[0], key, kind))
        if kind == "login" and '"%s\\0"' % store not in src[GLOGIN]:
            out.append("%s: glogin does not hand %s to the person" % (ids[0], store))
    return out


def check_consumers(src):
    out = []
    for ids, kind, _, consumer in table(src):
        if consumer == "-":
            if kind != "view":
                out.append("%s: no consumer" % ids[0])
            continue
        path, needle = consumer.split(":", 1)
        if not (ROOT / path).is_file() or needle not in read(path):
            out.append("%s: consumer %s not found" % (ids[0], consumer))
    gaps = sum(len(ids) for ids, kind, _, _ in table(src) if kind == "open")
    if gaps > MAX_OPEN:
        out.append("%d controls are open gaps, at most %d are accepted" % (gaps, MAX_OPEN))
    return out


def check_writers(src):
    files = {store[0] for store in schema(src).values() if store}
    out = []
    for name, text in src.items():
        if not name.startswith("kernel/user/settings/"):
            continue
        if "io.create(" in text and not name.endswith("setcore.fi"):
            out.append("%s creates a file itself" % name)
        if re.search(r"\bfile_write\(", text) and not name.endswith("setcore.fi"):
            out += ["%s writes %s past settingsd" % (name, f) for f in sorted(files) if '"%s\\0' % f in text]
    return out


def check_delivery(src):
    listed = {line.split()[0] for name in OVERLAYS for line in src[name].splitlines() if line.strip()}
    assets = set(re.findall(r'"(/etc/[\w./-]+)=etc/[\w./-]+"', src[IMAGE]))
    return ["%s is installed but never updated (overlay-assets.txt)" % a
            for a in sorted(assets - listed - DEVICE_OWNED)]


def check_theme_sum(src):
    inputs = re.findall(r"^static mut (ovr_(?!on\b|val\b)\w+|set_shadow|usr_tbclear|fx_mode):", src[THTOKENS], re.M)
    body = src[THAPPLY].split("fn theme_sum()", 1)[1].split("\nfn ", 1)[0]
    return ["theme_sum leaves out %s: the compositor never hears of it" % n
            for n in inputs if "thtokens." + n not in body]


CHECKS = [("every control has one row", check_ids), ("every stored value has a working store path", check_stores),
          ("every control has a consumer", check_consumers), ("no page writes a settingsd file itself", check_writers),
          ("installed settings files reach updated devices", check_delivery),
          ("the taskbar notices every theme value", check_theme_sum)]

# (what, check, file, old text, new text)
DOCTORED = [
    ("a control without a row", check_ids, SETIDS, "const K_LS: u64", "const K_NEW: u64 = 999\nconst K_LS: u64"),
    ("a control whose key left the schema", check_stores, SCHEMA, "setting pointer.size ", "setting pointer.gone "),
    ("a control without its reader", check_consumers, TABLE, "ptrcfg.fi:pointersize", "ptrcfg.fi:no_such_reader"),
    ("a page writing its own file", check_writers, "kernel/user/settings/setmouse.fi", "fn mouse_compose",
     "fn w() { io.create(0) }\nfn mouse_compose"),
    ("a schema that updates leave behind", check_delivery, OVERLAYS[0], "/etc/settings.schema ", "/etc/nothing "),
    ("shadow missing from theme_sum", check_theme_sum, THAPPLY, "h = mix(h, thtokens.set_shadow)", ""),
]


def sources():
    names = [TABLE, SETIDS, SCHEMA, THTOKENS, THAPPLY, GLOGIN, IMAGE, *OVERLAYS]
    names += [str(p.relative_to(ROOT)) for p in (ROOT / "kernel/user/settings").glob("*.fi")]
    return {name: read(name) for name in names}


def main():
    src, bad = sources(), 0
    for title, check in CHECKS:
        found = check(src)
        bad += bool(found)
        print("%s %s" % ("FAIL" if found else "OK  ", title))
        for line in found:
            print("       " + line)
    for what, check, name, old, new in DOCTORED:
        doctored = dict(src, **{name: src[name].replace(old, new, 1)})
        red = doctored[name] != src[name] and len(check(doctored)) > len(check(src))
        bad += not red
        print("%s counter-proof red: %s" % ("OK  " if red else "FAIL", what))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
