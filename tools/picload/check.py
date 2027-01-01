#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <oracle> <picture dir>: every picture of mkpictures.py through picture/picload.fi, judged against
Pillow (status, size, pixels) and against a memory ceiling. Exit 1 if anything differs."""
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageChops, ImageOps, ImageStat

Image.MAX_IMAGE_PIXELS = None
BUDGET = 16777216  # viewer/image/imgload.fi SHOWN_PIXELS
OK, DAMAGED, TOO_BIG, UNSUPPORTED = 0, 2, 3, 5
# name, status, peak memory in MiB the load may reach
CASES = [
    ("p12.jpg", OK, 60),
    ("p12-turned.jpg", OK, 60),
    ("p50.jpg", OK, 80),
    ("p50-progressive.jpg", OK, 260),
    ("big.png", OK, 240),
    ("small.png", OK, 20),
    ("broken.jpg", DAMAGED, 20),
    ("broken.png", DAMAGED, 20),
    ("text.jpg", UNSUPPORTED, 20),
    ("too-many-pixels.png", TOO_BIG, 20),
    ("too-many-bytes.jpg", TOO_BIG, 60),
]
# Both sides average the same boxes; what differs is rounding and the JPEG chroma filter.
MAX_MEAN_ERROR = 1.5


def reference(path, size):
    im = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    factor = im.width // size[0]
    return im if factor == 1 else im.reduce(factor, (0, 0, size[0] * factor, size[1] * factor))


def judge(oracle, path, want, limit_mib, work):
    raw = os.path.join(work, "out.raw")
    run = subprocess.run(["/usr/bin/time", "-f", "%e %M", oracle, path, str(BUDGET), raw],
                         capture_output=True, text=True, timeout=120)
    if run.returncode != 0:
        return "exit %d: %s" % (run.returncode, run.stderr.strip()[-200:]), ""
    said = dict(word.split("=") for word in run.stdout.split())
    seconds, peak_kib = run.stderr.split()[-2:]
    measured = "%ss %d MiB %sx%s" % (seconds, int(peak_kib) // 1024, said["w"], said["h"])
    if int(said["status"]) != want:
        return "status %s, expected %d" % (said["status"], want), measured
    if int(peak_kib) > limit_mib * 1024:
        return "peak memory above %d MiB" % limit_mib, measured
    if want != OK:
        return None, measured
    size = (int(said["w"]), int(said["h"]))
    ref = reference(path, size)
    got = Image.frombytes("RGB", size, open(raw, "rb").read(), "raw", "BGRX")
    if ref.size != got.size:
        return "size %s, Pillow says %s" % (got.size, ref.size), measured
    error = max(ImageStat.Stat(ImageChops.difference(ref, got)).mean)
    if error > MAX_MEAN_ERROR:
        return "pixels differ, mean error %.1f" % error, measured
    return None, measured + " mean error %.2f" % error


def main():
    oracle, pictures = sys.argv[1], sys.argv[2]
    failed = 0
    with tempfile.TemporaryDirectory() as work:
        for name, want, limit in CASES:
            problem, measured = judge(oracle, os.path.join(pictures, name), want, limit, work)
            failed += problem is not None
            print("  %s  %-22s %s %s" % ("FAIL" if problem else "OK  ", name, measured, problem or ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
