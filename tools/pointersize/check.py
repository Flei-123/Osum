#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# usage: check.py <scale> <level> <outdir-with-ppm> [<level1-outdir>]
# HERE must match the `klick` line of script.txt.
# Measures the pointer as the difference between the "here" and "away" pictures: the box must grow with the size step
# (24 px * scale * level, clamped to 96) and the arrow tip (= hotspot) must stay on the click position for every step.
import re, sys
import numpy as np

scale, level, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
base_out = sys.argv[4] if len(sys.argv) > 4 else None
HERE = (1100, 700)
TIP_DESIGN = 8  # arrow tip = hotspot, in 1/96 of the pointer side (kernel/gfx/cursor.fi header)
fails = 0


def ok(cond, msg):
    global fails
    print(("  OK    " if cond else "  FAIL  ") + msg)
    if not cond:
        fails += 1


def ppm(path):
    d = open(path, "rb").read()
    m = re.match(rb"P6\s+(\d+)\s+(\d+)\s+(\d+)\s", d)
    w, h = int(m.group(1)), int(m.group(2))
    return np.frombuffer(d[m.end():], dtype=np.uint8)[:w * h * 3].reshape(h, w, 3).astype(int)


def pointer_box(dirname):
    a, b = ppm(dirname + "/01-here.ppm"), ppm(dirname + "/02-away.ppm")
    diff = np.abs(a - b).sum(axis=2) > 60
    h, w = diff.shape
    # keep the empty desktop area around the "here" spot: no diagnostics ticker above, no widgets right, no parked pointer left
    keep = np.zeros_like(diff)
    keep[int(h * 0.4):int(h * 0.85), int(w * 0.3):int(w * 0.8)] = True
    diff &= keep
    ys, xs = np.nonzero(diff)
    if len(xs) == 0:
        return None
    return xs.min(), ys.min(), xs.max() - xs.min() + 1, ys.max() - ys.min() + 1


box = pointer_box(out)
ok(box is not None, "pointer visible in the picture")
if box:
    x0, y0, bw, bh = box
    g = min(24 * scale * level, 96)
    print("  box x0=%d y0=%d w=%d h=%d (expected side %d)" % (x0, y0, bw, bh, g))
    ok(0.55 * g <= bh <= g + 2 and 0.3 * g <= bw <= g + 2, "pointer box fits the side %d" % g)
    tip = TIP_DESIGN * g // 96
    slack = g // 24 + 1  # antialiased outline: the first visible pixel sits a little inside the tip
    ok(HERE[0] - tip <= x0 <= HERE[0] - tip + slack and HERE[1] - tip <= y0 <= HERE[1] - tip + slack,
       "hotspot scaled with the pointer: box corner %s, expected about %s" % ((x0, y0), (HERE[0] - tip, HERE[1] - tip)))
    if base_out:
        bx = pointer_box(base_out)
        ok(bx is not None and bh >= bx[3] * min(level, 96 // (24 * scale)) * 0.9 - 2,
           "pointer height grew with the step")
sys.exit(1 if fails else 0)
