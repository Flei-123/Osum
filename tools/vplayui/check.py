#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check.py <walk-outdir>: serial lines and screenshots of tools/vplayui/walk.txt."""
import re
import sys

SCREEN_W, SCREEN_H = 1280, 800
TASKBAR_H = 40
out = sys.argv[1]
with open(out + "/serial.txt", "rb") as handle:
    serial = handle.read().decode("latin1")


def check(name, good):
    print("  %s  %s" % ("OK  " if good else "FAIL", name))


def after(marker, pattern):
    """True when `pattern` appears somewhere behind the first `marker`."""
    start = serial.find(marker)
    return start >= 0 and re.search(pattern, serial[start:]) is not None


def image_rects():
    found = re.findall(r"vplay: rect name=image x=\d+ y=\d+ w=(\d+) h=(\d+)", serial)
    return [(int(w), int(h)) for w, h in found]


check("start screen offers Open", "vplay: rect name=open" in serial.split("vplay: ready")[0])
check("file dialog answered with a choice", "explorer: pick answer=1 name=" in serial)
check("the chosen file opened and plays", after("explorer: pick answer=1", r"vplay: open w=176 h=144"))
check("space pauses and resumes", after("vplay: state paused", r"vplay: state playing"))
check("volume keys and mute", after("vplay: volume=90", r"vplay: volume=0"))
check("tempo keys change the speed", after("vplay: speed=1250", r"vplay: speed=1000"))
check("arrow keys seek", len(re.findall(r"vplay: seek ms=", serial)) >= 3)
# The kernel logs the resize inside the syscall, so its line comes before the player's own.
check("F enters fullscreen over the whole screen", "vplay: view full" in serial and
      re.search(r"wm: voll id=\d+ an=1 x=0 y=0 w=%d h=%d" % (SCREEN_W, SCREEN_H), serial) is not None)
check("controls hide while playing fullscreen", after("vplay: view full", r"vplay: bar off"))
check("picture fills the screen with hidden controls", (SCREEN_W, SCREEN_H) in image_rects())
check("pointer movement brings the controls back", after("vplay: bar off", r"vplay: bar on"))
check("Esc leaves fullscreen", after("vplay: view full", r"wm: voll id=\d+ an=0"))
check("P makes a small window", after("vplay: view mini", r"vplay: rect name=image x=\d+ y=\d+ w=[1-9]\d\d h="))
def mini_bottom():
    """Lowest edge of the controls as last reported while the window was small."""
    start = serial.find("vplay: view mini")
    stop = serial.find("vplay: view normal", start)
    rects = re.findall(r"vplay: rect name=(\w+) x=\d+ y=\d+ w=\d+ h=(\d+) ax=\d+ ay=(\d+)", serial[start:stop])
    last = {name: int(y) + int(h) for name, h, y in rects}
    return max(last.values()) if start >= 0 and last else SCREEN_H


check("mini window lies above the taskbar", mini_bottom() <= SCREEN_H - TASKBAR_H)
check("mini window returns to normal", after("vplay: view mini", r"vplay: view normal"))
resume = re.search(r"vplay: resume ms=(\d+)", serial)
check("reopening resumes at the saved place", resume is not None and int(resume.group(1)) >= 3000)
check("media key reaches the player through the session",
      re.search(r"tbmedia: transport=340 sent=1", serial) is not None
      and after("tbmedia: transport=340", r"vplay: session cmd=4"))
check("media key pauses", after("vplay: session cmd=4", r"vplay: state paused"))
# Three opens: the dialog, the recent list and the dropped file.
check("a file dragged from the explorer opens", serial.count("vplay: open w=") >= 3)
drifts = [int(d) for d in re.findall(r"vplay: show i=\d+ pts=\d+ clock=\d+ drift=(-?\d+)", serial)]
check("frames are shown and stay with the clock (%d frames)" % len(drifts),
      len(drifts) > 100 and sorted(abs(d) for d in drifts)[len(drifts) * 95 // 100] <= 150)
check("no crash", "user fault" not in serial and "panic" not in serial.lower())
