#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import importlib.util
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("alttab_drive", os.path.join(HERE, "..", "alttab", "drive.py"))
ad = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ad)

KEYNAMES = {" ": "spc"}
ROWS1 = r"cliphist: row 0 gamma\s+cliphist: row 1 beta\s+cliphist: row 2 alpha"
ROWS2 = r"cliphist: row 0 beta\s+cliphist: row 1 gamma\s+cliphist: row 2 alpha"


def type_text(q, text):
    for ch in text:
        q.tap(KEYNAMES.get(ch, ch))
        time.sleep(0.2)


def color_box(path, rgb):
    # Pixel count and bounding box of exactly this colour; no picture content of the desktop has it.
    w, h, data = ad.ppm(path)
    xs, ys, n = [], [], 0
    at = data.find(bytes(rgb))
    while at >= 0:
        if at % 3 == 0:
            n += 1
            xs.append(at // 3 % w)
            ys.append(at // 3 // w)
        at = data.find(bytes(rgb), at + 1 if at % 3 else at + 3)
    if not n:
        return 0, 0, 0
    return n, max(xs) - min(xs) + 1, max(ys) - min(ys) + 1


def picture_facts(shot):
    facts = []
    red, rw, rh = color_box(shot, (220, 40, 40))
    green, gw, gh = color_box(shot, (30, 170, 60))
    print(f"red n={red} box={rw}x{rh}  green n={green} box={gw}x{gh}")
    facts.append(f"red_drawn={1 if red > 3000 else 0}")
    facts.append(f"green_drawn={1 if green > 1000 else 0}")
    facts.append(f"red_aspect={1 if rh and abs(rw / rh - 1.6) < 0.08 else 0}")
    facts.append(f"green_aspect={1 if gh and abs(gw / gh - 1 / 3) < 0.04 else 0}")
    return facts


def main():
    qmp_path, ser, out = sys.argv[1:4]
    tmo = float(sys.argv[4]) if len(sys.argv) > 4 else 40.0
    q = ad.Qmp(qmp_path)
    facts = []
    ad.wait_for(ser, r"eingabe: ber=", 0, 90)
    time.sleep(1.0)
    q.tap("shift")
    time.sleep(1.0)

    def text():
        return ad.serial_text(ser)

    def count(p):
        return len(re.findall(p, text()))

    def wait_count(p, n, t):
        end = time.time() + t
        while time.time() < end and count(p) < n:
            time.sleep(0.2)
        return count(p) >= n

    q.tap("meta_l", "r")
    got = wait_count(r"runbox: ready", 1, tmo)
    facts.append(f"run_ready={1 if got else 0}")
    if got:
        time.sleep(1.0)
        type_text(q, "cliphist put alpha beta gamma")
        q.tap("ret")
        facts.append(f"seed={1 if wait_count(r'cliphist: put n=3', 1, 25) else 0}")
    else:
        facts.append("seed=0")
    time.sleep(1.0)

    def popup(n):
        q.tap("meta_l", "v")
        return wait_count(r"cliphist: ready", n, tmo)

    r1 = popup(1)
    facts.append(f"open1={1 if r1 else 0}")
    time.sleep(1.5)
    t = text()
    q.call("screendump", filename=out + "/open1.ppm")
    facts.append(f"ring3={1 if 'cliphist: ready n=3 shown=3' in t else 0}")
    facts.append("rows1=%d" % (1 if re.search(ROWS1, t) else 0))
    if r1:
        q.tap("tab")
        time.sleep(0.6)
        q.tap("ret")
        facts.append(f"pick_beta={1 if wait_count(r'cliphist: pick 1 beta', 1, 20) else 0}")
        facts.append(f"head_beta={1 if wait_count(r'cliphist: head beta', 1, 10) else 0}")
        facts.append(f"closed1={1 if wait_count(r'cliphist: closed', 1, 10) else 0}")
    time.sleep(1.0)
    r2 = popup(2)
    facts.append(f"open2={1 if r2 else 0}")
    time.sleep(1.5)
    t = text()
    facts.append(f"ring4={1 if 'cliphist: ready n=4 shown=3' in t else 0}")
    facts.append("rows2=%d" % (1 if re.search(ROWS2, t) else 0))
    if r2:
        q.tap("3")
        facts.append(f"pick_digit={1 if wait_count(r'cliphist: pick 2 alpha', 1, 20) else 0}")
        facts.append(f"head_alpha={1 if wait_count(r'cliphist: head alpha', 1, 10) else 0}")
        wait_count(r"cliphist: closed", 2, 10)
    time.sleep(1.0)
    r3 = popup(3)
    facts.append(f"open3={1 if r3 else 0}")
    time.sleep(1.5)
    if r3:
        pos = len(text())
        q.tap("down")
        time.sleep(0.6)
        q.tap("ret")
        _, m = ad.wait_for(ser, r"cliphist: pick 2 ", pos, 20)
        facts.append(f"pick_down={1 if m else 0}")
        wait_count(r"cliphist: closed", 3, 10)
    time.sleep(1.0)
    picks = count(r"cliphist: pick ")
    r4 = popup(4)
    facts.append(f"open4={1 if r4 else 0}")
    time.sleep(1.5)
    if r4:
        q.tap("esc")
        wait_count(r"cliphist: closed", 4, 10)
    facts.append(f"esc_nopick={1 if count(r'cliphist: pick ') == picks else 0}")
    time.sleep(1.0)
    q.tap("meta_l", "r")
    wait_count(r"runbox: ready", 2, tmo)
    time.sleep(1.0)
    type_text(q, "cliphist putimg red green bad")
    q.tap("ret")
    facts.append(f"seed_img={1 if wait_count(r'cliphist: putimg n=3', 1, 25) else 0}")
    time.sleep(1.5)
    r5 = popup(5)
    facts.append(f"open5={1 if r5 else 0}")
    facts.append(f"thumbs={1 if wait_count(r'cliphist: thumb ', 3, 25) else 0}")
    facts.append(f"thumb_bad={1 if re.search(r'cliphist: thumb 0 0 0', text()) else 0}")
    time.sleep(2.0)
    q.call("screendump", filename=out + "/images.ppm")
    time.sleep(0.5)
    facts += picture_facts(out + "/images.ppm")
    pos = len(text())
    q.tap("right")
    time.sleep(0.6)
    q.tap("down")
    time.sleep(0.6)
    q.tap("meta_l", "v")
    _, m = ad.wait_for(ser, r"popup: closed the open cliphist", pos, 20)
    facts.append(f"second_closes={1 if m else 0}")
    time.sleep(3.0)
    facts.append(f"no_second_window={1 if count(r'cliphist: ready') == 5 else 0}")
    q.call("screendump", filename=out + "/closed.ppm")
    time.sleep(0.5)
    facts.append(f"window_gone={1 if color_box(out + '/closed.ppm', (220, 40, 40))[0] == 0 else 0}")
    r6 = popup(6)
    facts.append(f"third_opens={1 if r6 else 0}")
    time.sleep(2.0)
    pos = len(text())
    q.tap("right")
    time.sleep(0.6)
    q.tap("ret")
    _, m = ad.wait_for(ser, r"cliphist: pick 1 ", pos, 20)
    facts.append(f"pick_right={1 if m else 0}")
    time.sleep(1.5)
    pos = len(text())
    ready = count(r"runbox: ready")
    q.tap("meta_l", "r")
    wait_count(r"runbox: ready", ready + 1, tmo)
    time.sleep(1.5)
    q.tap("meta_l", "r")
    _, m = ad.wait_for(ser, r"popup: closed the open run", pos, 20)
    time.sleep(2.0)
    facts.append(f"run_toggle={1 if m and count(r'runbox: ready') == ready + 1 else 0}")
    open(out + "/scenes.txt", "w").write("\n".join(facts) + "\n")
    print("\n".join(facts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
