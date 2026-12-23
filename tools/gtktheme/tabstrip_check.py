#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""tabstrip_check.py sheet <css> | shot <ppm> <scale percent>: the Firefox tab strip keeps its own comfortable height.

`sheet` (host) is red when a rule on the tab strip sets any height again. `shot` measures the strip at the right window
edge, where only the bar tone is drawn (the caption buttons are transparent at rest), against FIREFOX_STRIP_H.
"""
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "linuxapps"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nativetokens  # noqa: E402

TOLERANCE_CSS_PX = 2
PROBE_INSET = 3        # columns left of the right window edge: clear of the rounded corner and the glyphs
FIRST_ROW = 12         # skip the corner rounding at the top
STEP = 6               # grey-level step that marks the end of the bar tone
STRIP_SELECTOR = re.compile(r"TabsToolbar|tabbrowser|\.tab-|:root")
HEIGHT_DECLARATION = re.compile(r"(--tab-[\w-]*(height|margin)|(min-|max-)?height|padding-block)\s*:")


def capping_rules(css):
    """Selectors of rules that size the tab strip."""
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    return [selector.strip() for selector, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css)
            if STRIP_SELECTOR.search(selector) and HEIGHT_DECLARATION.search(body)]


def check_sheet(path):
    rules = capping_rules(open(path, encoding="utf-8").read())
    if rules:
        print("red the sheet sizes the tab strip: %s" % "; ".join(rules))
        return 1
    print("green the sheet leaves the tab strip height to Firefox")
    return 0


def measured_height(img, box):
    x = box[2] - PROBE_INSET
    top = img.getpixel((x, box[1] + FIRST_ROW))
    for y in range(box[1] + FIRST_ROW, img.size[1]):
        pixel = img.getpixel((x, y))
        if max(abs(pixel[i] - top[i]) for i in range(3)) > STEP:
            return y - box[1]
    return None


def check_shot(path, scale):
    import csdcheck
    from PIL import Image
    img = Image.open(path).convert("RGB")
    box = csdcheck.bbox(img)
    if box is None:
        print("red no window in %s" % path)
        return 1
    want = nativetokens.FIREFOX_STRIP_H * scale // 100
    got = measured_height(img, box)
    ok = got is not None and abs(got - want) <= TOLERANCE_CSS_PX * scale // 100
    print("%s tab strip %s px, expected %d px at %d%%" % ("green" if ok else "red", got, want, scale))
    return 0 if ok else 1


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "sheet":
        return check_sheet(sys.argv[2])
    if len(sys.argv) == 4 and sys.argv[1] == "shot":
        return check_shot(sys.argv[2], int(sys.argv[3]))
    sys.exit(__doc__)


sys.exit(main())
