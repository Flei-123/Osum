#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Gate for the wallpaper files that ship with the system.

    check.py <repo_root>

Every picture file of assets/wallpaper-*.* and assets/wallpapers/ (recipes `.wall` are computed on the device and have no
fixed size) must
  - be a file kernel/user/uikit/wpimage.fi decodes: PNG, or a BASELINE JPEG (the decoder has no progressive mode),
    within the file and pixel limits that module names;
  - be at least half as wide as the reference screen (a bigger enlargement than 2x is what looked blurry);
  - show a Laplacian variance on the reference screen above the floor (measure.py).
A file under the width bar needs a line in lowres.tsv (name, smallest accepted width, reason); the line is stale (and fails)
once the file passes the bar, and the file may never get smaller than the recorded width.
"""
import glob
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure  # noqa: E402

REF_W, REF_H = 2496, 1664  # Surface Laptop 4, the screen the boss measured on
MIN_WIDTH = REF_W // 2
MIN_LAPVAR = 8.0  # the 480 px picture measured 1.6, the 1146 px one 17.2 on the reference screen
SOF_BASELINE = (0xC0, 0xC1)
SOF_OTHER = tuple(range(0xC2, 0xD0))
SOF_NOT_A_FRAME = (0xC4, 0xC8, 0xCC)
MAX_SAMPLING = 2  # kernel/user/jpeg.fi refuses a larger sampling factor


def limit(root, name):
    text = open(os.path.join(root, "kernel/user/uikit/wpimage.fi")).read()
    return int(re.search(r"const %s: u64 = (\d+)" % name, text).group(1))


def jpeg_problem(data):
    """None when kernel/user/jpeg.fi can decode the file, else the reason."""
    i = 2
    while i + 4 <= len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        m = data[i + 1]
        if m in SOF_BASELINE:
            ncomp = data[i + 9]
            for c in range(ncomp):
                h, v = data[i + 11 + c * 3] >> 4, data[i + 11 + c * 3] & 15
                if h > MAX_SAMPLING or v > MAX_SAMPLING:
                    return "sampling factor %dx%d is above %d" % (h, v, MAX_SAMPLING)
            return None
        if m in SOF_OTHER and m not in SOF_NOT_A_FRAME:
            return "not a baseline JPEG (marker FF%02X): progressive and arithmetic files are not decoded" % m
        i += 2 + struct.unpack(">H", data[i + 2:i + 4])[0]
    return "no frame header"


def lowres_table(root):
    table = {}
    for line in open(os.path.join(root, "tools/wallpaper/lowres.tsv")):
        if line.strip() and not line.startswith("#"):
            name, min_w, _reason = line.rstrip("\n").split("\t", 2)
            table[name] = int(min_w)
    return table


def wallpaper_files(root):
    found = glob.glob(os.path.join(root, "assets/wallpaper-*.*")) + glob.glob(os.path.join(root, "assets/wallpapers/*"))
    skip = (".wall", ".txt", ".md")
    return sorted(f for f in found if not f.endswith(skip))


def check_file(root, path, lowres, max_file, max_pixels):
    name = os.path.relpath(path, root)
    data = open(path, "rb").read()
    problems = []
    if len(data) >= max_file:
        problems.append("file is %d bytes, the loader reads at most %d" % (len(data), max_file - 1))
    if data[:2] == b"\xff\xd8":
        reason = jpeg_problem(data)
        if reason:
            problems.append(reason)
    elif data[:4] == measure.OSYM_MAGIC:
        problems.append("raw OSYM is for tests only: ship PNG or JPEG")
    img = measure.load(path)
    if img.width * img.height > max_pixels:
        problems.append("%dx%d is above the %d pixel limit" % (img.width, img.height, max_pixels))
    wanted = lowres.get(name)
    if img.width >= MIN_WIDTH and wanted is not None:
        problems.append("lowres.tsv entry is stale: %d px passes the %d px bar, delete the line" % (img.width, MIN_WIDTH))
    elif img.width < MIN_WIDTH and wanted is None:
        problems.append("%d px is below %d (half the %d px reference screen)" % (img.width, MIN_WIDTH, REF_W))
    elif wanted is not None and img.width < wanted:
        problems.append("%d px is smaller than the %d px recorded in lowres.tsv" % (img.width, wanted))
    shown, step = measure.cover_fit(img, REF_W, REF_H)
    lap = measure.laplacian_variance(shown)
    if lap < MIN_LAPVAR:
        problems.append("laplacian variance %.2f on %dx%d is below %.1f" % (lap, REF_W, REF_H, MIN_LAPVAR))
    return name, img, 1.0 / step, lap, problems


def main():
    root = sys.argv[1]
    lowres = lowres_table(root)
    max_file, max_pixels = limit(root, "MAX_FILE_BYTES"), limit(root, "MAX_SOURCE_PIXELS")
    files = wallpaper_files(root)
    bad = 0
    for path in files:
        name, img, enlarge, lap, problems = check_file(root, path, lowres, max_file, max_pixels)
        print("%s %s %dx%d enlarge=%.2fx lapvar=%.2f" % ("FAIL" if problems else "OK  ", name, img.width, img.height, enlarge, lap))
        for p in problems:
            print("      " + p)
        bad += bool(problems)
    if not files:
        print("FAIL no wallpaper file found")
        bad += 1
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
