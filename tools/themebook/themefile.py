#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The desktop look of a theme file for host scripts.

Theme files are read by the system's own reader (themetool over fui.themeio), never parsed here: a
second parser would drift from what the system shows.
"""
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
_BUILD = ". tools/lib/firnenv.sh >&2 && . tools/themebook/themefield.sh && theme_tool"
_tool = None


def _themetool():
    global _tool
    if _tool is None:
        _tool = subprocess.check_output(["bash", "-c", _BUILD], cwd=ROOT, text=True).strip()
    return _tool


def look(path):
    """name, mode and the [system] settings of the theme file, as a dict."""
    text = subprocess.check_output([_themetool(), "preset", os.path.abspath(path)], text=True)
    return dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
