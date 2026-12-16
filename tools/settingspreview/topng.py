#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Turn the runner's page-<N>.ppm files into page-<N>.png and report pages that did not render.

    topng.py <run-dir> <out-dir> <page>...

Exit status 1 when a page has no picture (non-zero runner status or missing PPM); its log is copied next to the others.
"""
import os
import shutil
import sys

from PIL import Image

RUNNER_TIMEOUT = 3  # osumrun exit code: the app never went idle, the picture is still written


def convert(run_dir, out_dir, page):
    base = "page-%s" % page
    ppm = os.path.join(run_dir, base + ".ppm")
    log = os.path.join(run_dir, base + ".log")
    rc_path = os.path.join(run_dir, base + ".rc")
    rc = int(open(rc_path).read().strip()) if os.path.exists(rc_path) else -1
    if os.path.exists(log):
        shutil.copyfile(log, os.path.join(out_dir, base + ".log"))
    if not os.path.exists(ppm):
        print("settingspreview: page %s FAILED (exit %d), see %s.log" % (page, rc, base))
        return False
    Image.open(ppm).save(os.path.join(out_dir, base + ".png"))
    if rc == RUNNER_TIMEOUT:
        print("settingspreview: page %s: timeout, picture may be incomplete" % page)
    return True


def main():
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    run_dir, out_dir, pages = sys.argv[1], sys.argv[2], sys.argv[3:]
    results = [convert(run_dir, out_dir, p) for p in pages]
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
