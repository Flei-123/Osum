#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""OCR judge for the unfolded Settings Wi-Fi tile: auto-connect check, Connect and Cancel must be on screen."""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageOps

OCR_ZOOM = 3
WANTED = {
    "auto-connect": r"automatically",
    "connect": r"\bConnect\b",
    "cancel": r"\bCancel\b",
}


def ocr(path):
    image = ImageOps.autocontrast(Image.open(path).convert("L"))
    image = image.resize((image.width * OCR_ZOOM, image.height * OCR_ZOOM), Image.LANCZOS)
    with tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "shot.png"
        image.save(png)
        run = subprocess.run(["tesseract", str(png), "-", "--psm", "11"], capture_output=True, text=True, check=False)
    return run.stdout


def main():
    text = ocr(sys.argv[1])
    seen = {name: re.search(rx, text, re.IGNORECASE) is not None for name, rx in WANTED.items()}
    print(" ".join("%s=%s" % item for item in seen.items()))
    sys.exit(0 if all(seen.values()) else 1)


if __name__ == "__main__":
    main()
