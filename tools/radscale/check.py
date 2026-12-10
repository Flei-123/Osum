#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check one radscale run: theme radii in points and the selected table row's corners.

    check.py <serial.txt> <desktop.png>

Reads the first `fuiscene: table-sel` line (kernel/user/fuiscene/fsradtrace.fi) and prints
one `OK <text>` / `FAIL <text>` line per check.
"""
import math
import re
import sys

from PIL import Image

CONTROL_PT = 4   # WinUI ControlCornerRadius: buttons, fields, list rows
OVERLAY_PT = 8   # WinUI OverlayCornerRadius: panels, flyouts, windows
MIN_CONTRAST = 6  # selection vs table background; below this the pixel test proves nothing
LINE = re.compile(rb"fuiscene: table-sel k(\d+)((?: [a-z_]+=\d+)+)")


def say(good, text):
    print(("OK " if good else "FAIL ") + text)


def read_trace(path):
    data = open(path, "rb").read().replace(b"\0", b"")
    m = LINE.search(data)
    if not m:
        return None
    return {k.decode(): int(v) for k, v in re.findall(rb"([a-z_]+)=(\d+)", m.group(2))}


def dist(a, b):
    return sum(abs(p - q) for p, q in zip(a, b))


def check_points(t, scale_m):
    for key, want in (("r_button", CONTROL_PT), ("r_field", CONTROL_PT),
                      ("r_panel", OVERLAY_PT), ("r_window", OVERLAY_PT)):
        say(t[key] == want, f"theme {key} = {t[key]} pt (want {want} pt, scale {scale_m / 1000:g})")
    want_px = (CONTROL_PT * scale_m + 500) // 1000
    say(t["r_px"] == want_px, f"selected row radius = {t['r_px']} px (want {want_px} px = {CONTROL_PT} pt)")
    return want_px


def check_corners(t, png, radius):
    im = Image.open(png).convert("RGB")
    x, y, w, h = t["x"], t["y"], t["w"], t["h"]
    px = lambda cx, cy: im.getpixel((cx, cy))
    sel = px(x + w // 2, y + 1)
    back = px(x - 2, y + h // 2)
    say(dist(sel, back) >= MIN_CONTRAST, f"selection {sel} differs from table background {back}")
    # The arc of radius r crosses the diagonal at r*(1-1/sqrt2) ~ 0.29 r from the corner:
    # one pixel further in is fill for r, but background for a 2-3x larger radius.
    d = math.ceil(0.3 * radius) + 1
    corners = ((x, y, 1, 1), (x + w - 1, y, -1, 1), (x, y + h - 1, 1, -1), (x + w - 1, y + h - 1, -1, -1))
    for cx, cy, sx, sy in corners:
        tip, inner = px(cx, cy), px(cx + sx * d, cy + sy * d)
        say(dist(tip, back) < dist(tip, sel), f"corner tip ({cx},{cy}) {tip} is rounded off")
        say(dist(inner, sel) < dist(inner, back),
            f"pixel {d} px in from ({cx},{cy}) {inner} is selection (radius ~{radius} px, not larger)")


def main():
    t = read_trace(sys.argv[1])
    if t is None:
        say(False, "no `fuiscene: table-sel` line (no selected table row traced)")
        return
    print(f"INFO trace {t}")
    radius = check_points(t, t["scale_m"])
    check_corners(t, sys.argv[2], radius)


if __name__ == "__main__":
    main()
