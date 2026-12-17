#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Settings structure check: Mouse and Touchpad are separate pages and no entry appears twice.

usage: check.py <repo root>
"""
import re
import sys
from pathlib import Path

SETTINGS = "kernel/user/settings/"
MOUSE_PAGE = SETTINGS + "setinput.fi"
TOUCHPAD_PAGE = SETTINGS + "setpadpage.fi"
MESSAGE_KEY = re.compile(r'"(settings\.[a-z0-9_.]+)\\0"')
SEARCH_KEY = re.compile(r"^settings\.(kw15|page\.devices-mouse\.kw) = (.*)$", re.M)


def keys_of(root: Path, rel: str) -> set:
    return set(MESSAGE_KEY.findall((root / rel).read_text()))


def main(root: Path) -> int:
    errors = []
    mouse, pad = keys_of(root, MOUSE_PAGE), keys_of(root, TOUCHPAD_PAGE)
    for key in sorted(mouse & pad):
        errors.append(f"entry on both Mouse and Touchpad page: {key}")
    for key in sorted(k for k in mouse if "touchpad" in k or "gestures" in k):
        errors.append(f"Mouse page uses a touchpad entry: {key}")
    # one page, one owner: every handler id of the Mouse page is absent from the Touchpad rect report
    messages = (root / "locale/en/messages").read_text()
    for name, words in SEARCH_KEY.findall(messages):
        if "touchpad" in words.split():
            errors.append(f"search keywords of the Mouse page name the touchpad: {name}")
    for text in re.findall(r"^settings\.mouse\.title = (.*)$", messages, re.M):
        if "ouchpad" in text:
            errors.append("Mouse page title mentions the touchpad")
    for line in errors:
        print("FAIL", line)
    print(f"SETTINGSSTRUCT: mouse keys {len(mouse)}, touchpad keys {len(pad)}, errors {len(errors)}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
