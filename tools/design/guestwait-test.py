#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Host test of guestwait.py: finished screendumps, redraw detection and the quiet wait."""
import os
import tempfile
import time

import guestwait

passed = failed = 0


def check(name, cond):
    global passed, failed
    passed, failed = passed + bool(cond), failed + (not cond)
    print("  %s %s" % ("OK  " if cond else "FAIL", name))


def ppm(width, height, lit=0):
    body = bytearray(width * height * 3)
    body[:lit * 3] = b"\xff" * (lit * 3)
    return b"P6\n%d %d\n255\n" % (width, height) + bytes(body)


with tempfile.TemporaryDirectory() as d:
    shot, serial = os.path.join(d, "s.ppm"), os.path.join(d, "serial.txt")
    image = ppm(200, 100)
    for name, data, want in (("whole dump", image, True), ("cut dump", image[:-1], False), ("header only", b"P6\n", False)):
        with open(shot, "wb") as f:
            f.write(data)
        check("ppm_complete: " + name, guestwait.ppm_complete(shot) is want)
    check("missing dump is not complete", not guestwait.ppm_complete(shot + ".none"))
    check("a caret is no redraw", not guestwait.redrawn(image, ppm(200, 100, 40)))
    check("a window is a redraw", guestwait.redrawn(image, ppm(200, 100, 5000)))

    with open(serial, "wb") as f:
        f.write(b"tafel: 1\nr3: pid=1\napp: ready\n")
    check("heartbeat lines are no activity", guestwait.activity(serial) == 1)

    took = guestwait.wait_quiet(lambda: image, serial, 10.0)
    check("a still guest ends the wait early", guestwait.FLOOR <= took < 3.0)
    check("the cap holds for a short wait", guestwait.wait_quiet(lambda: image, serial, 0.3) < 0.8)

    def chatty():
        with open(serial, "ab") as f:
            f.write(b"app: step\n")
        return image

    check("a talking guest runs into the cap", guestwait.wait_quiet(chatty, serial, 2.0) >= 2.0)
    frames = iter(range(1000))
    check("a redrawing screen runs into the cap",
          guestwait.wait_quiet(lambda: ppm(200, 100, 3000 * (next(frames) % 2)), serial, 2.0) >= 2.0)
    check("no frame is never quiet", guestwait.wait_quiet(lambda: None, serial, 1.5) >= 1.5)

print("GUESTWAIT: %d passed, %d failed" % (passed, failed))
raise SystemExit(1 if failed else 0)
