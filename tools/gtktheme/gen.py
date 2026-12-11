#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate the GTK3 themes Osum-light / Osum-dark (+ Firefox userChrome.css) from the fUi palette sources.

Dark roles come from assets/palette/dark.tsv, light roles from the ramp in assets/schemes/day.scheme, so GTK clients
(Firefox titlebar and widgets) never carry a colour of their own. Usage: gen.py write | check
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DARK_TSV = os.path.join(ROOT, "assets", "palette", "dark.tsv")
DAY_SCHEME = os.path.join(ROOT, "assets", "schemes", "day.scheme")
OUT_DIR = os.path.join(ROOT, "assets", "gtktheme")
TEMPLATE_DIR = os.path.dirname(os.path.abspath(__file__))
CLOSE_RED = "c42b1c"
WHITE = "ffffff"
# Win11 caption buttons: 46 px wide, square, full bar height.
CAPTION_BUTTON_WIDTH = 46


def read_dark():
    roles = {}
    for line in open(DARK_TSV, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        role, hexval = line.split("\t")[:2]
        roles[role] = hexval.strip().lower()
    return roles


def read_scheme():
    values = {}
    for line in open(DAY_SCHEME, encoding="utf-8"):
        if "=" in line and not line.startswith("#"):
            key, value = line.strip().split("=", 1)
            values[key] = value
    return values


def light_roles():
    s = read_scheme()
    # Same role names as dark.tsv; only roles the template uses are needed.
    return {
        "base": s["neutral100"], "surface": s["neutral50"], "surface_raised": s["neutral0"],
        "surface_hover": s["neutral200"], "button": s["neutral0"], "button_hover": s["neutral100"],
        "button_active": s["neutral200"], "field": s["neutral0"], "field_focus": s["neutral0"],
        "border": s["neutral300"], "border_strong": s["neutral400"], "separator": s["neutral200"],
        "text": s["neutral900"], "text_muted": s["neutral600"], "text_disabled": s["neutral400"],
        "text_on_accent": WHITE, "accent": s["accent"], "accent_hover": s["accent"], "accent_pressed": s["accent"],
        "ring": s["accent"], "selection": s["neutral200"], "selection_text": s["neutral900"],
        "error": s["danger"], "warning": s["warning"], "success": s["success"],
    }


def render(template, roles):
    css = open(os.path.join(TEMPLATE_DIR, template), encoding="utf-8").read()
    for name, value in dict(roles, close_red=CLOSE_RED, close_fg=WHITE).items():
        css = css.replace("{{%s}}" % name, "#" + value)
    css = css.replace("{{caption_width}}", str(CAPTION_BUTTON_WIDTH))
    if "{{" in css:
        raise SystemExit("gtktheme: unresolved placeholder in template")
    return css


def outputs():
    files = {}
    for name, roles in (("Osum-dark", read_dark()), ("Osum-light", light_roles())):
        files[os.path.join(OUT_DIR, name, "gtk-3.0", "gtk.css")] = render("gtk3.css.in", roles)
        # Firefox reads this from the profile (toolkit.legacyUserProfileCustomizations.stylesheets).
        files[os.path.join(OUT_DIR, name, "firefox", "userChrome.css")] = render("firefox-chrome.css.in", roles)
    return files


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in ("write", "check"):
        sys.exit(__doc__)
    stale = 0
    for path, text in outputs().items():
        if mode == "write":
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "w", encoding="utf-8").write(text)
        elif not os.path.exists(path) or open(path, encoding="utf-8").read() != text:
            print("gtktheme: stale %s (run gen.py write)" % os.path.relpath(path, ROOT))
            stale += 1
    sys.exit(1 if stale else 0)


main()
