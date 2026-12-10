#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check one radscale run: theme radii in points and the selected table row's radius in pixels.

    check.py <serial.txt>

Reads the first `fuiscene: table-sel` line (kernel/user/fuiscene/fsradtrace.fi) and prints
one `OK <text>` / `FAIL <text>` line per check.
"""
import re
import sys

CONTROL_PT = 4   # WinUI ControlCornerRadius: buttons, fields, list rows
OVERLAY_PT = 8   # WinUI OverlayCornerRadius: panels, flyouts, windows
LINE = re.compile(rb"fuiscene: table-sel k(\d+)((?: [a-z_]+=\d+)+)")


def say(good, text):
    print(("OK " if good else "FAIL ") + text)


def read_trace(path):
    data = open(path, "rb").read().replace(b"\0", b"")
    m = LINE.search(data)
    if not m:
        return None
    return {k.decode(): int(v) for k, v in re.findall(rb"([a-z_]+)=(\d+)", m.group(2))}


def check_points(t, scale_m):
    for key, want in (("r_button", CONTROL_PT), ("r_field", CONTROL_PT),
                      ("r_panel", OVERLAY_PT), ("r_window", OVERLAY_PT)):
        say(t[key] == want, f"theme {key} = {t[key]} pt (want {want} pt, scale {scale_m / 1000:g})")
    want_px = (CONTROL_PT * scale_m + 500) // 1000
    say(t["r_px"] == want_px, f"selected row radius = {t['r_px']} px (want {want_px} px = {CONTROL_PT} pt)")


def main():
    t = read_trace(sys.argv[1])
    if t is None:
        say(False, "no `fuiscene: table-sel` line (no selected table row traced)")
        return
    print(f"INFO trace {t}")
    check_points(t, t["scale_m"])


if __name__ == "__main__":
    main()
