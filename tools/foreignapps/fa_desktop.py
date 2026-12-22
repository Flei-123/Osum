# SPDX-License-Identifier: GPL-2.0-only
"""Freedesktop .desktop parsing, icon lookup and field-code stripping."""
import os
import re

CATEGORY_MAP = (("AudioVideo", "Media"), ("Audio", "Media"), ("Video", "Media"), ("Graphics", "Media"),
                ("Game", "Games"), ("Network", "Internet"), ("WebBrowser", "Internet"),
                ("TerminalEmulator", "System"), ("System", "System"), ("Settings", "System"))
DEFAULT_CATEGORY = "Productivity"
ICON_EXTS = (".png", ".svg", ".xpm")
FIELD_CODE = re.compile(r"%[a-zA-Z%]")


def parse(text):
    entry, inside = {}, False
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("["):
            inside = line == "[Desktop Entry]"
        elif inside and "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            if "[" not in key:  # skip localized variants, keep the plain key
                entry[key.strip()] = value.strip()
    return entry


def is_visible(entry):
    return entry.get("NoDisplay") != "true" and entry.get("Hidden") != "true"


def pick(entries, app):
    visible = [e for e in entries if is_visible(e)] or entries
    for entry in visible:
        words = exec_command(entry).split()
        if words and os.path.basename(words[0]) == app:
            return entry
    return visible[0]


def category(entry):
    cats = [c for c in entry.get("Categories", "").split(";") if c]
    for wanted, store in CATEGORY_MAP:
        if wanted in cats:
            return store
    return DEFAULT_CATEGORY


def exec_command(entry):
    """Command without field codes; first token is the program."""
    return " ".join(FIELD_CODE.sub("", entry.get("Exec", "")).split())


def mime_types(entry):
    return [m for m in entry.get("MimeType", "").split(";") if m]


def find_icon(root, name):
    """Largest raster icon (or svg) named <name> under root; None if absent."""
    if not name:
        return None
    best, best_size = None, -1
    for base, _dirs, files in os.walk(root):
        for fname in files:
            stem, ext = os.path.splitext(fname)
            if stem == name and ext in ICON_EXTS or fname == name:
                path = os.path.join(base, fname)
                size = os.path.getsize(path) + (1 << 40 if ext == ".svg" else 0)
                if size > best_size:
                    best, best_size = path, size
    return best
