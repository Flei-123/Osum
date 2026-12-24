#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check that both copies of the brand mark still come from assets/brand/mark.svg.

usage: source.py [--selftest]
"""
import io
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]
MARK_SVG = ROOT / "assets/brand/mark.svg"
SIGNET = ROOT / "assets/brand/signet-1024.png"
START_BUTTON = ROOT / "kernel/user/taskbar/tbstartlogo.fi"
SIGNET_EDGE = "1024"
# Another librsvg version may round an edge pixel differently.
MAX_CHANNEL_DIFF = 8


def embedded_svg(source):
    match = re.search(r'mark_svg: \[u8; \d+\] = "((?:[^"\\]|\\.)*)"', source)
    return match.group(1).replace('\\"', '"').removesuffix("\\0") if match else ""


def start_button_matches(svg):
    return embedded_svg(START_BUTTON.read_text()) == svg.strip()


def signet_matches(svg):
    command = ["rsvg-convert", "-w", SIGNET_EDGE, "-h", SIGNET_EDGE]
    png = subprocess.run(command, input=svg.encode(), check=True, capture_output=True).stdout
    # Premultiplied: the colour of a fully transparent pixel means nothing.
    render, stored = (Image.open(f).convert("RGBA").convert("RGBa") for f in (io.BytesIO(png), SIGNET))
    if render.size != stored.size:
        return False
    return max(high for _, high in ImageChops.difference(render, stored).getextrema()) <= MAX_CHANNEL_DIFF


def main(argv):
    svg = MARK_SVG.read_text()
    if "--selftest" in argv:
        changed = svg.replace("#0062be", "#be6200")
        return 0 if changed != svg and not start_button_matches(changed) and not signet_matches(changed) else 1
    results = {"start button": start_button_matches(svg), "signet-1024.png": signet_matches(svg)}
    for name, good in results.items():
        print("  %s: %s" % (name, "matches mark.svg" if good else "DIFFERS from mark.svg"))
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
