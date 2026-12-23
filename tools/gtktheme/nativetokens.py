# SPDX-License-Identifier: GPL-2.0-only
"""Native window-frame metrics (scale 1, CSS px) read from the same Firn sources the window manager uses.

GTK and Firefox draw their own title bar, so its height, button width and corner radius must come from the native
frame tokens, never from a second number in the templates. Scale does not appear here: the compositor scales CSS px.
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Firefox's own tab strip (36 px tab + 2 x 4 px margin), the same height as its address bar row. The caption buttons
# inside it stretch to this height, so it is not the native title bar height.
FIREFOX_STRIP_H = 44

WMGEOM = os.path.join(ROOT, "kernel", "ui", "wm", "wmgeom.fi")
WMLAYOUT = os.path.join(ROOT, "kernel", "ui", "wm", "wmlayout.fi")
TOKENS = os.path.join(ROOT, "lib", "fui", "tokens.fi")


def _first(path, pattern):
    match = re.search(pattern, open(path, encoding="utf-8").read())
    if not match:
        raise SystemExit("gtktheme: %s not found in %s" % (pattern, os.path.relpath(path, ROOT)))
    return int(match.group(1))


def native_metrics():
    """Title bar height (frame + bar + 1, i.e. TITLE_H0), caption button width, window corner radius, body text px."""
    return {
        "bar_height": _first(WMGEOM, r"const TITLE_H0: u64 = (\d+)"),
        "caption_width": _first(WMLAYOUT, r"const CAP_W0: u64 = (\d+)"),
        "window_radius": _first(TOKENS, r"if level == R_LARGE \{\s*return px\((\d+), s\)"),
        "title_font": _first(TOKENS, r"if role == T_BODY \{\s*return px\((\d+), s\)"),
    }


def shell_vars(scale_pct):
    """Firefox caption geometry in screen px for pointer scripts: centre row below the window top, button centres from
    the right edge. `scale_pct` is the client's scale (wayd rounds the UI scale up to a whole output scale)."""
    m = native_metrics()
    half_button = m["caption_width"] * scale_pct // 200
    return {
        "CAPTION_MID_Y": FIREFOX_STRIP_H * scale_pct // 200,
        "CLOSE_BTN_FROM_RIGHT": half_button,
        "MAX_BTN_FROM_RIGHT": 3 * half_button,
        "MIN_BTN_FROM_RIGHT": 5 * half_button,
    }


if __name__ == "__main__":
    import sys
    if len(sys.argv) != 3 or sys.argv[1] != "--shell":
        sys.exit("usage: nativetokens.py --shell <scale percent>")
    for name, value in shell_vars(int(sys.argv[2])).items():
        print("%s=%d" % (name, value))
