#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Writes the file manager's themed pictures: glass folders and labelled file sheets.

    python3 tools/icons/glass_icons.py [output-dir]     (default: assets/icons/explorer)

One body per family, only the white sign or the label differs, so the set stays uniform.
Drawn on a 24-unit grid (the registry's icon gate centres on 12/12).
"""
import os
import sys

HEAD = '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 24 24">\n'

FOLDER_DEFS = """<defs>
<linearGradient id="back" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0a63c4"/><stop offset="1" stop-color="#0c8aa6"/></linearGradient>
<linearGradient id="front" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3db7ff"/><stop offset="0.55" stop-color="#119fdc"/><stop offset="1" stop-color="#16c0c0"/></linearGradient>
</defs>
"""

FOLDER_BODY = """<path d="M2.25 6A2.25 2.25 0 0 1 4.5 3.75H9.4C10.2 3.75 10.8 4.05 11.2 4.55L12.3 5.9H19.5A2.25 2.25 0 0 1 21.75 8.15V16.5H2.25Z" fill="url(#back)"/>
<rect x="2.25" y="7.9" width="19.5" height="12.35" rx="2.4" fill="url(#front)"/>
<path d="M3 10.2A2 2 0 0 1 4.9 8.6H19.1A2 2 0 0 1 21 10.2" fill="none" stroke="#ffffff" stroke-opacity="0.6" stroke-width="0.45"/>
"""

# White signs, centred on the folder front (12, 14.1).
FOLDER_SIGNS = {
    "folder": "",
    "desktop": '<rect x="8.6" y="11.2" width="6.8" height="4.6" rx="0.8"/><path d="M12 15.8V17.4M10.2 17.4H13.8"/>',
    "downloads": '<path d="M12 11V15.8M9.9 13.8L12 15.9L14.1 13.8M9.3 17.6H14.7"/>',
    "documents": '<path d="M9.6 10.8H12.9L14.6 12.5V17.6H9.6ZM11 13.9H13.2M11 15.6H13.2"/>',
    "pictures": '<rect x="8.6" y="11" width="6.8" height="6.4" rx="0.9"/><circle cx="10.6" cy="13" r="0.6"/><path d="M9 16.8L11.2 14.9L12.6 16.1L13.9 15L15.2 16.1"/>',
    "music": '<circle cx="10.1" cy="16.4" r="1.1"/><circle cx="14" cy="15.6" r="1.1"/><path d="M11.2 16.4V11.9L15.1 11.1V15.6"/>',
    "videos": '<rect x="8.6" y="11" width="6.8" height="6.4" rx="1.1"/><path d="M11.1 12.7L13.7 14.2L11.1 15.7Z"/>',
}

SHEET = """<path d="M5.25 4A2 2 0 0 1 7.25 2H13.9L19.1 7.2V19.9A2 2 0 0 1 17.1 21.9H7.25A2 2 0 0 1 5.25 19.9Z" fill="#eaf2ff" stroke="#64789c" stroke-width="1.1"/>
<path d="M13.9 2V5.3A1.9 1.9 0 0 0 15.8 7.2H19.1Z" fill="#b5c8e6"/>
"""

BAND = '<rect x="2.9" y="12.4" width="14.2" height="6.6" rx="1.8" fill="{tone}"/>\n'

# Stroke letters on a 2.6 x 3.6 cell, origin at the cell's top left corner.
LETTERS = {
    "A": "M0 3.6L1.3 0L2.6 3.6M0.5 2.4H2.1",
    "D": "M0 0H1.1C3.1 0 3.1 3.6 1.1 3.6H0Z",
    "F": "M2.4 0H0V3.6M0 1.7H1.9",
    "G": "M2.5 0.6C1.4 -0.6 0 0.4 0 1.8C0 3.4 1.6 4.2 2.6 3V2H1.5",
    "I": "M1.3 0V3.6M0.5 0H2.1M0.5 3.6H2.1",
    "M": "M0 3.6V0L1.3 2L2.6 0V3.6",
    "P": "M0 3.6V0H1.5C2.9 0 2.9 2 1.5 2H0",
    "T": "M0 0H2.6M1.3 0V3.6",
    "X": "M0.1 0L2.5 3.6M2.5 0L0.1 3.6",
    "Z": "M0.1 0H2.5L0.1 3.6H2.5",
}

LABEL_FILES = {
    "file-pdf": ("#d64550", "PDF"),
    "file-text": ("#5d6f8f", "TXT"),
    "file-image": ("#7a5cf0", "IMG"),
    "file-archive": ("#c39a1c", "ZIP"),
}

SIGN_FILES = {
    "file-audio": ("#2f6fe0", '<circle cx="8.3" cy="17" r="0.9"/><path d="M9.2 17V13.9L12.6 13.2V16.3"/><circle cx="11.7" cy="16.3" r="0.9"/>'),
    "file-video": ("#e07b1f", '<path d="M8.4 13.7L12.3 15.7L8.4 17.7Z"/>'),
    "file-program": ("#1f9d63", '<path d="M7.6 14L9.6 15.7L7.6 17.4M10.8 17.4H13.6"/>'),
}


def stroked(shapes, width):
    return ('<g fill="none" stroke="#ffffff" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round">%s</g>\n'
            % (width, shapes))


def label(word):
    cells = []
    for index, letter in enumerate(word):
        cells.append('<path transform="translate(%.2f 13.9)" d="%s"/>' % (4.4 + index * 4.15, LETTERS[letter]))
    return stroked("".join(cells), "0.95")


def folder(sign):
    body = HEAD + FOLDER_DEFS + FOLDER_BODY
    if sign:
        body += stroked(sign, "0.8")
    return body + "</svg>\n"


def sheet(tone=None, extra=""):
    body = HEAD + SHEET
    if tone:
        body += BAND.format(tone=tone) + extra
    return body + "</svg>\n"


def pictures():
    for name, sign in FOLDER_SIGNS.items():
        yield name, folder(sign)
    yield "file", sheet()
    for name, (tone, word) in LABEL_FILES.items():
        yield name, sheet(tone, label(word))
    for name, (tone, shapes) in SIGN_FILES.items():
        yield name, sheet(tone, stroked(shapes, "0.9"))


def main(argv):
    target = argv[1] if len(argv) > 1 else "assets/icons/explorer"
    os.makedirs(target, exist_ok=True)
    for name, text in pictures():
        with open(os.path.join(target, name + ".svg"), "w", encoding="utf-8") as handle:
            handle.write(text)


if __name__ == "__main__":
    main(sys.argv)
