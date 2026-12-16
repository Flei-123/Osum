# SPDX-License-Identifier: GPL-2.0-only
"""Post-mortem for a device that stopped answering: the last answers the bridge server stored for it.

usage: python3 lastjobs.py DEVICE_ID [COUNT] [CHARS]

The bridge server keeps one file per finished job under /srv/bruecke/devices/<id>/ (HHMMSS-<job>.txt, first line
`ende <exit code>`). They survive a dead device, so the last commands before the silence (ota status, ESP config
dumps, the reboot call) can be read without the device. Only the first CHARS characters of each file are printed
(default 300) and passphrase-like values are masked.
"""
import os
import re
import sys
import time

JOB_DIR = os.environ.get("HW_WALK_JOB_DIR", "/srv/bruecke/devices")
DEFAULT_COUNT = 15
DEFAULT_CHARS = 300
SECRET = re.compile(r"(psk|pass|password|key)=\S+", re.IGNORECASE)


def newest_files(device_dir, count):
    names = [n for n in os.listdir(device_dir) if n.endswith(".txt")]
    names.sort(key=lambda n: os.path.getmtime(os.path.join(device_dir, n)))
    return names[-count:]


def show(device_dir, name, chars):
    path = os.path.join(device_dir, name)
    with open(path, encoding="utf-8", errors="replace") as f:
        text = SECRET.sub(r"\1=<hidden>", f.read(chars))
    stamp = time.strftime("%H:%M:%S", time.gmtime(os.path.getmtime(path)))
    print("=== %s %s (%d bytes)" % (stamp, name, os.path.getsize(path)))
    print(text.rstrip())


def main(argv):
    if not argv:
        sys.exit(__doc__)
    device_dir = os.path.join(JOB_DIR, argv[0])
    if not os.path.isdir(device_dir):
        sys.exit("lastjobs: no job directory %s" % device_dir)
    count = int(argv[1]) if len(argv) > 1 else DEFAULT_COUNT
    chars = int(argv[2]) if len(argv) > 2 else DEFAULT_CHARS
    for name in newest_files(device_dir, count):
        show(device_dir, name, chars)


if __name__ == "__main__":
    main(sys.argv[1:])
