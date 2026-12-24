#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Records and judges the screen from the loader picture to the desktop.

capture <monitor-socket> <serial-log> <permille> <outdir> <timeout-s>
judge <outdir>
diag <outdir>
"""
import glob
import os
import socket
import sys
import time

from PIL import Image, ImageChops

REF_HEIGHT = 1080
SPIN_HALF_REF = 16
DOT_RADIUS_REF = 3
PERMILLE = 1000
LIT_MIN = 20
# The logo is several thousand pixels; an empty screen above the spinner has none.
LOGO_LIT_MIN = 500
# Share of pixels that may differ between two looks at the finished desktop (clock, widgets arriving).
DESKTOP_DIFF_MAX = 0.25
# A few diagnostic text rows light far more pixels than this.
TEXT_LIT_MIN = 300
SPINNER_STATES_MIN = 3
# The permille the kernel also logs rounds the exact centre row by up to a pixel.
MASK_MARGIN = 2
# The kernel logs the handover; a few more looks catch a late black frame.
SETTLE_S = 4
DONE_MARK = b"fb: boot splash handed over"
MONITOR_WAIT_S = 0.15


def spinner_box(width, height, permille):
    half = max(1, SPIN_HALF_REF * height // REF_HEIGHT)
    pad = max(1, DOT_RADIUS_REF * height // REF_HEIGHT) + 1 + MASK_MARGIN
    cx, cy = width // 2, height * permille // PERMILLE
    return cx - half - pad, cy - half - pad, cx + half + pad, cy + half + pad


def masked(img, box):
    """The frame without its spinner: everything that must not change while the splash is up."""
    out = img.copy()
    out.paste((0, 0, 0), box)
    return out


class Monitor:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)
        self.sock.settimeout(5)

    def screendump(self, path):
        if os.path.exists(path):
            os.remove(path)
        self.sock.sendall(("screendump %s\n" % path).encode())
        time.sleep(MONITOR_WAIT_S)
        try:
            self.sock.recv(65536)
            return Image.open(path).convert("RGB")
        except (OSError, SyntaxError, ValueError):
            return None


def serial_has(path, mark):
    with open(path, "rb") as log:
        return mark in log.read()


def capture(monitor_path, serial, permille, outdir, timeout):
    """Saves every frame that differs from the previous one outside the spinner box."""
    monitor = Monitor(monitor_path)
    end, settle_end = time.time() + timeout, None
    previous, first, saved, spinners = None, None, 0, set()
    while time.time() < end and (settle_end is None or time.time() < settle_end):
        img = monitor.screendump(outdir + "/current.ppm")
        if settle_end is None and serial_has(serial, DONE_MARK):
            settle_end = time.time() + SETTLE_S
        if img is None:
            continue
        box = spinner_box(img.width, img.height, permille)
        rest = masked(img, box).tobytes()
        if first is None:
            first = rest
        if rest == first:
            spinners.add(img.crop(box).tobytes())
        if rest != previous:
            previous = rest
            img.save("%s/state%03d.ppm" % (outdir, saved))
            saved += 1
    with open(outdir + "/meta.txt", "w") as meta:
        meta.write("%d %d\n" % (permille, len(spinners)))
    print("states %d, spinner phases on the loader picture %d" % (saved, len(spinners)))


def differing_share(a, b):
    if a.size != b.size:
        return 1.0
    gray = ImageChops.difference(a, b).convert("L")
    return 1.0 - gray.histogram()[0] / (a.width * a.height)


def lit_count(img, region):
    return sum(img.crop(region).convert("L").histogram()[LIT_MIN + 1:])


def logo_present(img, box):
    return lit_count(img, (0, 0, img.width, box[1])) >= LOGO_LIT_MIN


def load_states(outdir):
    with open(outdir + "/meta.txt") as meta:
        permille, phases = (int(v) for v in meta.read().split())
    states = [Image.open(p).convert("RGB") for p in sorted(glob.glob(outdir + "/state*.ppm"))]
    return states, phases, spinner_box(states[0].width, states[0].height, permille)


def judge(outdir):
    """Loader picture, then the desktop, and nothing else in between or after."""
    states, phases, box = load_states(outdir)
    if len(states) < 2:
        print("direct=False: only %d screen states" % len(states))
        return False
    logo = logo_present(states[0], box)
    final = states[-1]
    strays = [i for i, s in enumerate(states[1:], 1) if differing_share(s, final) > DESKTOP_DIFF_MAX]
    direct = logo and not strays and differing_share(states[0], final) > DESKTOP_DIFF_MAX
    print("direct=%s logo=%s stray states %s of %d" % (direct, logo, strays[:8], len(states)))
    print("moving=%s (%d spinner phases)" % (phases >= SPINNER_STATES_MIN, phases))
    return direct


def diagnostics(outdir):
    """Text appears below the spinner while everything above it stays, until the desktop replaces both."""
    states, _, box = load_states(outdir)
    above = (0, 0, states[0].width, box[1])
    below = (0, box[3], states[0].width, states[0].height)
    logo = states[0].crop(above).tobytes()
    final = states[-1]
    shown = logo_present(states[0], box) and any(
        s.crop(above).tobytes() == logo and lit_count(s, below) >= TEXT_LIT_MIN for s in states[1:])
    strays = [i for i, s in enumerate(states[1:], 1)
              if s.crop(above).tobytes() != logo and differing_share(s, final) > DESKTOP_DIFF_MAX]
    print("diag=%s text=%s stray states %s of %d" % (shown and not strays, shown, strays[:8], len(states)))
    return shown and not strays


if __name__ == "__main__":
    if sys.argv[1] == "capture":
        capture(sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5], int(sys.argv[6]))
    else:
        verdict = {"judge": judge, "diag": diagnostics}[sys.argv[1]]
        sys.exit(0 if verdict(sys.argv[2]) else 1)
