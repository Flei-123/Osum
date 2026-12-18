#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate the GTK3 themes Osum-light / Osum-dark (+ Firefox userChrome.css) from the fUi palette sources.

Dark roles come from assets/palette/dark.tsv, light roles from the ramp in assets/schemes/day.scheme, so GTK clients
(Firefox titlebar and widgets) never carry a colour of their own. Usage: gen.py write | check
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # `python3 -I` drops the script dir
import nativetokens  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DARK_TSV = os.path.join(ROOT, "assets", "palette", "dark.tsv")
DAY_SCHEME = os.path.join(ROOT, "assets", "schemes", "day.scheme")
OUT_DIR = os.path.join(ROOT, "assets", "gtktheme")
TEMPLATE_DIR = os.path.dirname(os.path.abspath(__file__))
CLOSE_RED = "c42b1c"
WHITE = "ffffff"
# Caption buttons: square corners, 10 px line glyphs; bar height, button width, radius and font follow the native frame.
GLYPH_SIZE = 10
# Firefox tab = strip height minus this margin on both sides (matches --tab-block-margin below).
TAB_BLOCK_MARGIN = 2
# Firefox toolbar icon size; the tab-strip buttons get just enough padding to fit the strip (default 8 px padding = 32 px).
TOOLBAR_ICON_PX = 16
# Hover/pressed overlay strength (percent of the text colour); Win11 uses a similar light veil.
HOVER_PERCENT = 14
ACTIVE_PERCENT = 22
# Outputs: the GTK themes plus ONE userChrome.css for both modes (light roles plain, dark roles via prefers-color-scheme).
CHROME_OUT = os.path.join(ROOT, "assets", "xfx", "userChrome.css")
GLYPHS = {
    "min": "M0 5.5h10",
    "max": "M.5.5h9v9h-9z",
    "restore": "M2.5 2.5v-2h7v7h-2M.5 2.5h7v7h-7z",
    "close": "M.5.5l9 9m0-9l-9 9",
}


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


def glyph_uri(path, color):
    """Inline SVG data URI with a fixed stroke colour: `context-stroke` is not honoured for data: images in chrome CSS."""
    svg = ("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 10' fill='none' stroke='%%23%s'>"
           "<path d='%s'/></svg>" % (color, path))
    return "data:image/svg+xml," + svg.replace("<", "%3C").replace(">", "%3E")


def render(template, roles, dark_roles=None):
    css = open(os.path.join(TEMPLATE_DIR, template), encoding="utf-8").read()
    dark = dark_roles or {}
    values = dict(roles, close_red=CLOSE_RED, close_fg=WHITE)
    values.update({"dark_" + name: value for name, value in dark.items()})
    for name, value in values.items():
        css = css.replace("{{%s}}" % name, "#" + value)
    native = nativetokens.native_metrics()
    css = css.replace("{{caption_width}}", str(native["caption_width"])).replace("{{caption_height}}", str(native["bar_height"]))
    css = css.replace("{{bar_height}}", str(native["bar_height"])).replace("{{window_radius}}", str(native["window_radius"]))
    css = css.replace("{{title_font}}", str(native["title_font"]))
    tab_height = native["bar_height"] - 2 * TAB_BLOCK_MARGIN
    css = css.replace("{{strip_button_padding}}", str(max(0, (tab_height - TOOLBAR_ICON_PX) // 2)))
    css = css.replace("{{tab_height}}", str(native["bar_height"] - 2 * TAB_BLOCK_MARGIN)).replace("{{tab_margin}}", str(TAB_BLOCK_MARGIN))
    css = css.replace("{{glyph_size}}", str(GLYPH_SIZE))
    css = css.replace("{{hover_pct}}", str(HOVER_PERCENT)).replace("{{active_pct}}", str(ACTIVE_PERCENT))
    for name, path in GLYPHS.items():
        css = css.replace("{{icon_%s}}" % name, glyph_uri(path, roles["text"]))
        css = css.replace("{{dark_icon_%s}}" % name, glyph_uri(path, dark.get("text", roles["text"])))
        css = css.replace("{{white_icon_%s}}" % name, glyph_uri(path, WHITE))
    if "{{" in css:
        raise SystemExit("gtktheme: unresolved placeholder in template")
    return css


def outputs():
    files = {}
    for name, roles in (("Osum-dark", read_dark()), ("Osum-light", light_roles())):
        files[os.path.join(OUT_DIR, name, "gtk-3.0", "gtk.css")] = render("gtk3.css.in", roles)
    # Firefox reads this from the profile (toolkit.legacyUserProfileCustomizations.stylesheets); xfxrun copies it there.
    files[CHROME_OUT] = render("firefox-chrome.css.in", light_roles(), read_dark())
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
