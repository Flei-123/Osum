#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Verdict of the window probe.  judge.py SERIAL SHOT.ppm JAVA_PROBES EXPECTED_RED

Fails on a red check that expected-red.txt does not list, and on a listed one that is green again.
"""
import re
import sys

COLOURS = {b"\xff\x00\x00", b"\x00\xff\x00", b"\x00\x00\xff", b"\xff\xff\xff"}
MIN_PIXELS = 30000  # a quadrant of the 640x360 window holds 57600
MARKERS = {"window": r"^PROBE window ok", "input": r"^PROBE input keys=[1-9]", "sound": r"^PROBE sound ok .*OrientOS output"}


def colours_on_screen(path):
    with open(path, "rb") as handle:
        data = handle.read()
    magic, width, height, _depth, pixels = data.split(maxsplit=4)
    if magic != b"P6":
        raise SystemExit("not a binary PPM: " + path)
    counts = dict.fromkeys(COLOURS, 0)
    for at in range(0, int(width) * int(height) * 3, 3):
        pixel = pixels[at:at + 3]
        if pixel in counts:
            counts[pixel] += 1
    return all(count >= MIN_PIXELS for count in counts.values())


def read(path):
    with open(path, encoding="latin-1") as handle:
        return handle.read()


def results(serial, shot, probes):
    checks = {name: bool(re.search(pattern, serial, re.M)) for name, pattern in MARKERS.items()}
    try:
        checks["pixels"] = colours_on_screen(shot)
    except FileNotFoundError:
        checks["pixels"] = False
    for name in re.findall(r"^t (java-\S+)", probes, re.M):
        checks[name] = bool(re.search(r"^APPS-RESULT %s ok" % re.escape(name), serial, re.M))
    return checks


def main(argv):
    if len(argv) != 4:
        raise SystemExit(__doc__)
    checks = results(read(argv[0]), argv[1], read(argv[2]))
    expected = {line.split()[0] for line in read(argv[3]).splitlines() if line.strip() and not line.startswith("#")}
    for name, ok in checks.items():
        print("%-20s %s%s" % (name, "ok" if ok else "red", " (expected)" if name in expected else ""))
    wrong = sorted(name for name, ok in checks.items() if ok == (name in expected))
    print("verdict: %s" % ("unexpected: " + " ".join(wrong) if wrong else "as expected"))
    sys.exit(1 if wrong else 0)


if __name__ == "__main__":
    main(sys.argv[1:])
