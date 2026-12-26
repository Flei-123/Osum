#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# After the guest quit: what the ordinary account changed must be on the disk (that is what survives a reboot).
# With --expect-red (counter-proof boot) every one of these must be missing.
import os
import subprocess
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")

# (what, file, text that must be in it)
CHECKS = [
    ("window shadow is stored", "/etc/theme.conf", "\nshadow=on"),
    ("transparency is stored", "/etc/theme.conf", "\ntransparency=off"),
    ("text smoothing is stored", "/etc/textsmooth.conf", "\nmode=auto"),
    ("interface font is stored", "/etc/fonts.conf", "sans=/lib/fonts/"),
    ("pointer size is stored", "/etc/mouse.conf", "\npointersize="),
]


def guest_file(disk, path):
    mkfs = os.path.join(ROOT, "tools", "osum", "mkfs.py")
    run = subprocess.run([sys.executable, "-I", mkfs, "cat", disk, path], capture_output=True)
    return "\n" + run.stdout.decode("latin-1") if run.returncode == 0 else ""


def main(run_dir, expect_red):
    disk, bad = os.path.join(run_dir, "disk.img"), 0
    for what, path, text in CHECKS:
        found = text in guest_file(disk, path)
        good = found != expect_red
        bad += not good
        label = "counter-proof, NOT " + what if expect_red else what
        print("%s %s (%s)" % ("OK  " if good else "FAIL", label, path))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], "--expect-red" in sys.argv[2:]))
