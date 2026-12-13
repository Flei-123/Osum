"""Open every preinstalled GUI app on a real device, screenshot it, record crashes.

Usage: python3 -I tools/qa/hwfx/appwalk.py <device-id> <out-dir> [app,app,...]
Apps are started only as `/bin/sh -c "/bin/<app> > /tmp/<app>.walk 2>&1 &"` (never via the
launcher). Only processes started by this script are killed afterwards.
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "hw_walk"))
from bridge import Bridge  # noqa: E402

DEFAULT_APPS = ["settings", "explorer", "term", "nedit", "taskmgr", "pdfview", "store", "trashbin",
                "calc", "camera", "disks", "viewer", "charmap", "devmgr", "certus", "netview",
                "widgetdemo", "welcome", "files", "bench"]
SETTLE_S = 4


def pids_of(b, name):
    text = b.run("/bin/ps", timeout=20).body
    found = []
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 8 and parts[0].isdigit() and parts[-1].startswith(name[:15]):
            found.append(int(parts[0]))
    return found


def walk_one(b, app, out):
    before = set(pids_of(b, app))
    b.run('/bin/sh -c "/bin/%s > /tmp/%s.walk 2>&1 &"' % (app, app))
    time.sleep(SETTLE_S)
    shot = b.job("screenshot", "", "", timeout=30)
    if shot.http == 200 and shot.text:
        with open("%s/%s.png" % (out, app), "wb") as f:
            f.write(shot.text.encode("latin1"))
    now = set(pids_of(b, app))
    new = sorted(now - before)
    log = b.run("/bin/cat /tmp/%s.walk" % app, timeout=20).body.strip()[:300]
    for pid in new:
        b.run("/bin/kill %d" % pid)
    return "%s | alive=%s new_pids=%s | out=%r" % (app, bool(new), new, log)


def main():
    device, out = sys.argv[1], sys.argv[2]
    apps = sys.argv[3].split(",") if len(sys.argv) > 3 else DEFAULT_APPS
    os.makedirs(out, exist_ok=True)
    b = Bridge(device=device)
    with open(out + "/walk.txt", "w") as report:
        for app in apps:
            line = walk_one(b, app, out)
            report.write(line + "\n")
            report.flush()


main()
