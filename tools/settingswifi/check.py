#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from ocrfaint import brought_out

OCR_ZOOM = 3
PANE_LEFT_FRACTION = 0.2
PANE_TOP_FRACTION = 0.14
REASON = r"no\s+wi-?fi\s+adapter\s+detected"
REFRESH = r"\bRefresh\b"
BUTTON_BLUE_MAX_RED = 70
BUTTON_BLUE_MIN_BLUE = 200
BUTTON_BLUE_GREEN_RANGE = (70, 130)
BUTTON_MIN_ROWS = 15
# Label-fit buttons are only ~80 px wide at scale 1 and their label rows break a wider run;
# 3 % still clears the 1-2 px focus lines (at most 4 rows) by a wide margin.
BUTTON_MIN_WIDTH_FRACTION = 0.03


def read_words(image):
    with tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "shot.png"
        image.save(png)
        run = subprocess.run(["tesseract", str(png), "-", "--psm", "11"],
                             capture_output=True, text=True, check=False)
    return run.stdout


def ocr_text(path):
    """(words readable as drawn, words readable once faint ones are brought out too)"""
    image = Image.open(path).convert("RGB")
    left = int(image.width * PANE_LEFT_FRACTION)
    top = int(image.height * PANE_TOP_FRACTION)
    image = image.crop((left, top, image.width, image.height))
    image = image.resize((image.width * OCR_ZOOM, image.height * OCR_ZOOM), Image.LANCZOS)
    plain = read_words(image)
    return plain, plain + read_words(brought_out(image))


def is_button_blue(pixel):
    red, green, blue = pixel
    low, high = BUTTON_BLUE_GREEN_RANGE
    return red < BUTTON_BLUE_MAX_RED and low < green < high and blue > BUTTON_BLUE_MIN_BLUE


def has_primary_button(path):
    image = Image.open(path).convert("RGB")
    pixels = image.load()
    min_width = int(image.width * BUTTON_MIN_WIDTH_FRACTION)
    rows = 0
    for y in range(image.height):
        width = sum(1 for x in range(image.width) if is_button_blue(pixels[x, y]))
        rows = rows + 1 if width >= min_width else 0
        if rows >= BUTTON_MIN_ROWS:
            return True
    return False


def facts(words, shot):
    plain, all_words = words
    seen = {"reason": re.search(REASON, all_words, re.IGNORECASE) is not None,
            "refresh": re.search(REFRESH, all_words) is not None,
            "lit": re.search(REFRESH, plain) is not None,
            "connect": has_primary_button(shot)}
    print("ocr " + " ".join("%s=%s" % item for item in seen.items()))
    return seen


def judge_noadapter(words, shot):
    seen = facts(words, shot)
    # Refresh stays visible but greyed with its reason (caps rule); a readable label or a blue button would be operable.
    return seen["reason"] and seen["refresh"] and not seen["lit"] and not seen["connect"]


def judge_adapter(words, shot):
    seen = facts(words, shot)
    return seen["lit"] and not seen["reason"]


JUDGES = {"noadapter": judge_noadapter, "adapter": judge_adapter}


def main():
    kind, shot = sys.argv[1], sys.argv[2]
    sys.exit(0 if JUDGES[kind](ocr_text(shot), shot) else 1)


if __name__ == "__main__":
    main()
