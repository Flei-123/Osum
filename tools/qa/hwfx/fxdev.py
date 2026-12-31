"""Measure Firefox start/page-load on a real device through the bridge.

Usage: python3 -I tools/qa/hwfx/fxdev.py <device-id> <url> <out-dir> [seconds] [start-menu-x,y firefox-x,y]
Device side: a sampler script logs uptime + `ps` once per second; Firefox is started
like a user does (start menu -> Firefox tile) because `xfx start` from the bridge shell runs as
root without the user display. Host side: screenshots run in parallel to see when the page
becomes visible. Host clock marks go to <out-dir>/marks.txt (seconds since sampler start).
"""
import contextlib
import os
import signal
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "hw_walk"))
from bridge import Bridge  # noqa: E402

SAMPLER = """/bin/cat /proc/uptime > /tmp/fxm.t0
i=0
while [ $i -lt %(n)d ]; do
/bin/cat /proc/uptime >> /tmp/fxm.log
/bin/ps >> /tmp/fxm.log
/bin/cat /proc/meminfo >> /tmp/fxm.log
/bin/sleep 1
i=$((i + 1))
done
echo done > /tmp/fxm.done
"""


def must(reply, what):
    if reply.http != 200 or reply.job_status not in ("ok", ""):
        raise SystemExit("%s failed: http=%s status=%s %s" % (what, reply.http, reply.job_status, reply.text[:120]))
    return reply


URL_FILE = "/etc/xfx.url"


@contextlib.contextmanager
def start_page(bridge, url):
    """Firefox reads its start page from URL_FILE on every start, so the device gets its old state back."""
    before = bridge.read(URL_FILE)
    if before.http != 200:
        raise SystemExit("cannot read %s: http=%s" % (URL_FILE, before.http))
    # SIGTERM would skip the finally block
    signal.signal(signal.SIGTERM, lambda number, frame: sys.exit(128 + number))
    try:
        must(bridge.job("write", URL_FILE, url + "\n"), "write url")
        yield
    finally:
        if before.refused:
            must(bridge.run("/bin/rm " + URL_FILE), "remove url")
        else:
            must(bridge.job("write", URL_FILE, before.body), "restore url")


def main():
    device, url, out = sys.argv[1], sys.argv[2], sys.argv[3]
    seconds = int(sys.argv[4]) if len(sys.argv) > 4 else 40
    os.makedirs(out, exist_ok=True)
    b = Bridge(device=device)
    with start_page(b, url):
        measure(b, out, seconds)


def measure(b, out, seconds):
    start_menu = tuple(int(v) for v in (sys.argv[5] if len(sys.argv) > 5 else "791,1630").split(","))
    firefox_tile = tuple(int(v) for v in (sys.argv[6] if len(sys.argv) > 6 else "1325,950").split(","))
    must(b.run("/bin/xfx stop"), "xfx stop")
    for path in ("/tmp/fxm.log", "/tmp/fxm.done", "/tmp/fxm.t0"):
        b.run("/bin/rm " + path)
    must(b.job("write", "/tmp/fxm.sh", SAMPLER % dict(n=seconds)), "write sampler")
    start = time.time()
    must(b.run('/bin/sh -c "/bin/sh /tmp/fxm.sh > /tmp/fxm.out 2>&1 &"'), "start sampler")
    marks = open(out + "/marks.txt", "w")
    time.sleep(3)
    must(b.job("input", "tap %d %d 1 1" % start_menu), "tap start")
    time.sleep(1.5)
    must(b.job("input", "tap %d %d 1 1" % firefox_tile), "tap firefox")
    marks.write("firefox tile tapped at %.1f s\n" % (time.time() - start))
    marks.flush()
    shot = 0
    while time.time() - start < seconds + 5:
        r = b.job("screenshot", "", "", timeout=30)
        if r.http == 200:
            with open("%s/shot-%02d-t%03d.png" % (out, shot, int(time.time() - start)), "wb") as f:
                f.write(r.text.encode("latin1"))
        shot += 1
    log = b.read("/tmp/fxm.log", timeout=60)
    with open(out + "/fxm.log", "w") as f:
        f.write(log.text)
    t0 = b.read("/tmp/fxm.t0")
    with open(out + "/fxm.t0", "w") as f:
        f.write(t0.text)


main()
