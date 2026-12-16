#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import subprocess
import sys
import tempfile

from PIL import Image

KEY_PATTERN = re.compile(r"\b[a-z]{2,}(?:\.[a-z0-9_]+){1,3}\b")
FILE_SUFFIXES = {"img", "mb", "com", "org", "net", "de", "elf", "txt", "conf"}
UPSCALE = 2


def ocr_text(path):
    with tempfile.TemporaryDirectory() as tmp:
        big = tmp + "/big.png"
        src = Image.open(path).convert("L")
        src.resize((src.width * UPSCALE, src.height * UPSCALE)).save(big)
        run = subprocess.run(["tesseract", big, "-", "--psm", "11"],
                             capture_output=True, text=True, check=True)
    return run.stdout


def raw_keys(text):
    found = []
    for token in KEY_PATTERN.findall(text):
        if token.rsplit(".", 1)[-1] not in FILE_SUFFIXES:
            found.append(token)
    return sorted(set(found))


def main():
    if len(sys.argv) < 2:
        print("usage: rawkeys.py <png> [<png> ...]")
        return 2
    status = 0
    for path in sys.argv[1:]:
        text = ocr_text(path)
        keys = raw_keys(text)
        print("%s: words=%d raw_keys=%s" % (path, len(text.split()), ",".join(keys) or "-"))
        if keys:
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main())
