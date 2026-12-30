#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""OCR judge for the enterprise Wi-Fi tile (gate eaptile): `check.py <stage> <picture.ppm>`.

Stages: open (the 802.1X fields), bottom (password, auto-connect, Cancel), missing (the message after
Connect without a login), saved (the network was stored: the picked row offers Forget). Prints one
summary line, exit 0 = all found.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageOps

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from ocrfaint import brought_out

OCR_ZOOM = 3
# Neither layout pass reads every button: a column of text (4) drops a word on a neutral button beside the accent
# one, sparse text (11) drops it on a white button. The judge takes both.
OCR_LAYOUTS = ("4", "11")
WHITE_INK_THRESHOLD = 170
# Regexes are loose on purpose: Tesseract drops spaces and splits words at the small flyout font sizes.
STAGES = {
    "open": {
        "method": r"Sign-?\s*in\s*method",
        "user": r"User\s*name",
        "certificate": r"Server\s*cert",
    },
    "bottom": {
        "password": r"Password",
        "auto": r"Connect\s*automatically",
        "cancel": r"\bCancel\b",
    },
    "missing": {
        "message": r"Enter\s*user\s*name\s*and\s*password",
    },
    "saved": {
        "forget": r"Forget",
    },
}
# Text that must NOT be on screen at a stage: the old, wrong message for a missing user name.
FORBIDDEN = {"missing": {"old password message": r"8\s*to\s*63"}}


def white_ink_mask(rgb):
    # Dark-theme secondary buttons (white text on dark grey) sit next to the bright accent button,
    # which skews Otsu thresholding; keeping only near-white pixels isolates their text cleanly.
    r, g, b = rgb.split()
    min_ch = ImageChops.darker(ImageChops.darker(r, g), b)
    return min_ch.point(lambda p: 0 if p > WHITE_INK_THRESHOLD else 255)


def ocr(path):
    shot = Image.open(path).convert("RGB")
    # The flyout is anchored bottom right; without the wallpaper half Tesseract keeps the small button labels.
    rgb = shot.crop((shot.width // 2, 0, shot.width, shot.height))
    base = ImageOps.autocontrast(rgb.convert("L"))
    variants = (base, ImageOps.invert(base), white_ink_mask(rgb), brought_out(rgb))
    out = []
    with tempfile.TemporaryDirectory() as tmp:
        for idx, variant in enumerate(variants):
            png = Path(tmp) / ("shot_%d.png" % idx)
            variant.resize((variant.width * OCR_ZOOM, variant.height * OCR_ZOOM), Image.LANCZOS).save(png)
            for layout in OCR_LAYOUTS:
                run = subprocess.run(["tesseract", str(png), "-", "--psm", layout], capture_output=True, text=True, check=False)
                out.append(run.stdout)
    return "\n".join(out)


def main():
    stage, picture = sys.argv[1], sys.argv[2]
    text = ocr(picture)
    seen = {name: re.search(rx, text, re.IGNORECASE) is not None for name, rx in STAGES[stage].items()}
    for name, rx in FORBIDDEN.get(stage, {}).items():
        seen["no " + name] = re.search(rx, text, re.IGNORECASE) is None
    print(" ".join("%s=%s" % item for item in seen.items()))
    sys.exit(0 if all(seen.values()) else 1)


if __name__ == "__main__":
    main()
