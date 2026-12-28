#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

# The ten groups of the side list are all a scaled-up window shows.
MIN_TABS = 10
MIN_OCR_RATIO = 0.7
MIN_ELLIPSIS_PREFIX = 10
OCR_ZOOM = 3
SIDEBAR_LEFT_RATIO = 0.045
SIDEBAR_WIDTH_RATIO = 0.3


def read_messages(path):
    messages = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if " = " in line:
            key, value = line.split(" = ", 1)
            messages[key] = value
    return messages


def route_titles(pagemap, messages):
    titles = {}
    heads = set()
    for line in Path(pagemap).read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[0] == "page":
            slug = parts[2][len("settings://"):].replace("/", "-")
            titles[int(parts[1])] = messages.get("settings.page.%s.title" % slug)
            if slug and "-" not in slug.replace("time-language", "time_language"):
                heads.add(int(parts[1]))
    return titles, heads


def traced_tabs(serial):
    tabs = {}
    for raw in Path(serial).read_bytes().decode("utf-8", "replace").splitlines():
        match = re.search(r"wlib: tab i=(\d+) .* t=(.*)$", raw)
        if match:
            tabs[int(match.group(1))] = match.group(2).strip()
    return tabs


def ocr_sidebar(shot, lang):
    image = Image.open(shot).convert("RGB")
    image = image.crop((int(image.width * SIDEBAR_LEFT_RATIO), 0, int(image.width * SIDEBAR_WIDTH_RATIO), image.height))
    image = image.resize((image.width * OCR_ZOOM, image.height * OCR_ZOOM), Image.LANCZOS)
    with tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "sidebar.png"
        image.save(png)
        run = subprocess.run(["tesseract", str(png), "-", "-l", lang, "--psm", "6"],
                             capture_output=True, text=True, check=False)
    return run.stdout.lower()


def title_seen(title, text):
    lowered = title.lower()
    if lowered in text:
        return True
    return any(re.search(re.escape(lowered[:cut]) + r"\.{2,3}", text) for cut in range(len(lowered) - 1, MIN_ELLIPSIS_PREFIX - 1, -1))


def ellipsis_main(shot, lang, pattern):
    text = ocr_sidebar(shot, lang)
    found = re.search(pattern, text) is not None
    print("ellipsis pattern %r %s" % (pattern, "found" if found else "missing"))
    sys.exit(0 if found else 1)


def main():
    if sys.argv[1] == "ellipsis":
        ellipsis_main(*sys.argv[2:5])
    serial, messages_path, pagemap, shot, lang = sys.argv[1:6]
    titles, heads = route_titles(pagemap, read_messages(messages_path))
    tabs = traced_tabs(serial)
    mismatches = [(i, tabs[i], titles[i]) for i in sorted(tabs) if titles.get(i) and tabs[i] != titles[i]]
    text = ocr_sidebar(shot, lang)
    # Only the group heads sit in the sidebar; the other traced tabs are page rows in the content area.
    shown = [titles[i] for i in sorted(tabs) if titles.get(i) and i in heads]
    found = [t for t in shown if title_seen(t, text)]
    ratio = len(found) / len(shown) if shown else 0.0
    print("tabs=%d mismatches=%d %s ocr=%d/%d" % (len(tabs), len(mismatches), mismatches[:3], len(found), len(shown)))
    ok = len(tabs) >= MIN_TABS and not mismatches and ratio >= MIN_OCR_RATIO
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
