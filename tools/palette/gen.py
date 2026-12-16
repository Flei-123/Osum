#!/usr/bin/env python3
import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SNAPSHOT = os.path.join(ROOT, "assets", "palette", "dark.tsv")
PRIMITIVES = os.path.join(ROOT, "assets", "palette", "primitives.tsv")
OUT_FI = os.path.join(ROOT, "kernel", "user", "uitheme", "thdark.fi")
OUT_CSS = os.path.join(ROOT, "reports", "mockups", "palette-dark.css")
OUT_WM = os.path.join(ROOT, "kernel", "ui", "wm", "wmrole.fi")

# assets/palette/dark.tsv is the source of truth for these roles (Win11-neutral dark palette).
ROLES = [
    "base",
    "surface",
    "surface_raised",
    "surface_hover",
    "button",
    "button_hover",
    "button_active",
    "field",
    "field_focus",
    "border",
    "border_strong",
    "separator",
    "text",
    "text_muted",
    "text_disabled",
    "text_on_accent",
    "accent",
    "accent_hover",
    "accent_pressed",
    "ring",
    "selection",
    "selection_text",
    "error",
    "warning",
    "success",
]

SURFACE_BINDINGS = [
    ("S_SURFACE", "surface"),
    ("S_SURFACE_RAISED", "surface_raised"),
    ("S_SURFACE_SUNKEN", "base"),
    ("S_SURFACE_HOVER", "surface_hover"),
    ("S_SURFACE_PRESSED", "button_active"),
    ("S_CONTROL", "button"),
    ("S_CONTROL_HOVER", "button_hover"),
    ("S_CONTROL_PRESSED", "button_active"),
    ("S_FIELD", "field"),
    ("S_TEXT_PRIMARY", "text"),
    ("S_TEXT_SECONDARY", "text_muted"),
    ("S_TEXT_DISABLED", "text_disabled"),
    ("S_BORDER", "border"),
    ("S_BORDER_STRONG", "border_strong"),
]

ACCENT_BINDINGS = [
    ("S_ACCENT", "accent"),
    ("S_ACCENT_HOVER", "accent_hover"),
    ("S_ACCENT_PRESSED", "accent_pressed"),
    ("S_ON_ACCENT", "text_on_accent"),
    ("S_BORDER_FOCUS", "ring"),
    ("S_SELECTION", "selection"),
    ("S_ON_SELECTION", "selection_text"),
]

STATUS_BINDINGS = [
    ("S_DANGER", "error"),
    ("S_WARNING", "warning"),
    ("S_SUCCESS", "success"),
]


def read_snapshot():
    rows = []
    for line in open(SNAPSHOT, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        role, hexs, src = line.split("\t")
        rows.append((role, hexs, src))
    return rows


def read_primitives():
    rows = []
    for line in open(PRIMITIVES, encoding="utf-8"):
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            slot, hexs = line.split("\t")
            rows.append((slot, hexs))
    return rows


def render_primitives():
    out = ["fn primitives_builtin() {"]
    for slot, hexs in read_primitives():
        if slot.isdigit():
            out.append("    thtokens.neutral[(%s) as usize] = 0x00%s" % (slot, hexs))
        else:
            out.append("    thtokens.sch_%s = 0x00%s" % (slot, hexs))
    out += ["}", ""]
    return out


def render_fi(rows):
    pal = {r: h for r, h, _ in rows}
    out = ["// SPDX-License-Identifier: GPL-2.0-only", "profile kernel", "", "import uitheme.thtokens", ""]
    for role in ROLES:
        out.append("const DARK_%s: u64 = 0x00%s" % (role.upper(), pal[role]))
        out.append("")
    out += [
        "fn active() -> bool {",
        "    if thtokens.sch_high != 0 {",
        "        return false",
        "    }",
        "    return thtokens.sch_pal != 0",
        "}",
        "",
    ]
    for fn, binds in (("bind_surfaces", SURFACE_BINDINGS), ("bind_accent", ACCENT_BINDINGS), ("bind_status", STATUS_BINDINGS)):
        out.append("fn %s() {" % fn)
        for s, role in binds:
            out.append("    thtokens.sem[(thtokens.%s) as usize] = DARK_%s" % (s, role.upper()))
        out.append("}")
        out.append("")
    out += render_primitives()
    return "\n".join(out)


def render_wm(rows):
    pal = {r: h for r, h, _ in rows}
    out = ["// SPDX-License-Identifier: GPL-2.0-only", "profile kernel", ""]
    for role in ROLES:
        out.append("const ROLE_%s: u64 = 0x%s" % (role.upper(), pal[role]))
        out.append("")
    return "\n".join(out)


def render_css(rows):
    out = [":root[data-theme=\"xoffi-dark\"] {"]
    for role, hexs, _ in rows:
        out.append("    --c-%s: #%s;" % (role.replace("_", "-"), hexs))
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["write", "check"])
    args = ap.parse_args()
    rows = read_snapshot()
    fi, css, wm = render_fi(rows), render_css(rows), render_wm(rows)
    if args.mode == "write":
        open(OUT_FI, "w", encoding="utf-8").write(fi)
        os.makedirs(os.path.dirname(OUT_CSS), exist_ok=True)
        open(OUT_CSS, "w", encoding="utf-8").write(css)
        open(OUT_WM, "w", encoding="utf-8").write(wm)
        return
    bad = 0
    for path, want in ((OUT_FI, fi), (OUT_CSS, css), (OUT_WM, wm)):
        have = open(path, encoding="utf-8").read() if os.path.exists(path) else None
        if have != want:
            print("DRIFT %s" % os.path.relpath(path, ROOT))
            bad += 1
    print("palette check: %s" % ("FAIL" if bad else "OK"))
    sys.exit(1 if bad else 0)


main()
