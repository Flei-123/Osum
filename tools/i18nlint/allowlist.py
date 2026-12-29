# SPDX-License-Identifier: GPL-2.0-only
"""The one list of literals that look like message keys but are not (allow.txt)."""
import os

ALLOW_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "allow.txt")


def load():
    """Return (literals, extra key prefixes)."""
    entries = set()
    for line in open(ALLOW_FILE, encoding="utf-8"):
        if line.strip() and not line.startswith("#"):
            entries.add(line.strip())
    prefixes = {entry[1:] for entry in entries if entry.startswith("@")}
    return {entry for entry in entries if not entry.startswith("@")}, prefixes
