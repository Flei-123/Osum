# SPDX-License-Identifier: GPL-2.0-only
"""QEMU monitor key names for typing text, per keyboard layout of the guest."""

US = {" ": "spc", "-": "minus", ".": "dot", ",": "comma", "/": "slash", "_": "shift-minus",
      ":": "shift-semicolon", ";": "semicolon", "=": "equal", "+": "shift-equal", "?": "shift-slash",
      "&": "shift-7", "%": "shift-5", "@": "shift-2"}

# QEMU names keys by their US position, so a German guest needs other names for the same character.
DE = {" ": "spc", "-": "slash", ".": "dot", ",": "comma", "/": "shift-7", "_": "shift-slash",
      ":": "shift-dot", ";": "shift-comma", "=": "shift-0", "+": "bracket_right", "?": "shift-minus",
      "&": "shift-6", "%": "shift-5", "@": "alt_r-q", "y": "z", "z": "y", "Y": "shift-z", "Z": "shift-y"}

LAYOUTS = {"us": US, "de": DE}


def key_name(ch, layout="us"):
    named = LAYOUTS[layout].get(ch)
    if named:
        return named
    return "shift-" + ch.lower() if ch.isalpha() and ch.isupper() else ch
