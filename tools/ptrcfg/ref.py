#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import winaccel_ref

DENOM = 25600
# Device classes: nominal (report rate in Hz, resolution in dpi), see kernel/drv/hid/ptrcfg.fi.
DEVICES = {0: (125, 1000), 1: (100, 500)}


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def gain(accel, mag, dev=0):
    if accel == 0:
        return 256
    rate, dpi = DEVICES[dev]
    return winaccel_ref.gain_q8(mag, rate, dpi)


class Ptr:
    def __init__(self, speed, accel, nat, dev=0):
        self.speed = clamp(speed, 10, 400)
        self.accel = clamp(accel, 0, 1)
        self.nat = 1 if nat else 0
        self.dev = dev
        self.rem = [0, 0]

    def axis(self, v, mag, i):
        gn = gain(self.accel, mag, self.dev)
        if self.speed == 100 and gn == 256:
            return v
        total = v * self.speed * gn + self.rem[i]
        q = abs(total) // DENOM
        out = -q if total < 0 else q
        self.rem[i] = total - out * DENOM
        return out

    def wheel(self, r):
        return -r if self.nat else r


def case(idx, sp, ac, nat, dev, k):
    p = Ptr(sp, ac, nat, dev)
    sx = sy = 0
    for i in range(24):
        dx = ((i % 12) + 1) * k
        dy = ((i * 5) % 7) * k
        if i % 3 == 1:
            dx = -dx
        if i % 4 == 2:
            dy = -dy
        mg = max(abs(dx), abs(dy))
        sx += p.axis(dx, mg, 0)
        sy += p.axis(dy, mg, 1)
    return "ptrcfg: case %d sp=%d ac=%d dev=%d k=%d x=%d y=%d w=%d" % (
        idx, p.speed, p.accel, dev, k, sx, sy, p.wheel(1))


# (speed, accel, natural, device class, packet scale k); accel 1 = Enhance pointer precision. Cases 6/7 reach the
# extrapolated segment beyond the last knee (counts per ms above 40), case 7 also checks the clamps.
CASES = [(100, 0, 0, 0, 1), (200, 0, 0, 0, 1), (50, 0, 0, 0, 1), (100, 1, 0, 0, 1), (150, 1, 1, 0, 4),
         (400, 1, 0, 0, 12), (10, 1, 1, 0, 30), (9999, 99, 0, 0, 30), (100, 1, 0, 1, 1), (100, 1, 0, 1, 12),
         (100, 0, 0, 1, 12)]


def e2e_accel(dev, label):
    # One 20-count packet, speed 100, Enhance pointer precision on: the pointer starts at x=100.
    p = Ptr(100, 1, 0, dev)
    return "ptrcfg: e2e %s x=%d" % (label, 100 + p.axis(20, 20, 0))


def e2e():
    p = Ptr(200, 0, 1)
    mg = 10
    dx = p.axis(10, mg, 0)
    dy = p.axis(4, mg, 1)
    return "ptrcfg: e2e x=%d y=%d w=%d" % (100 + dx, 100 - dy, p.wheel(1))


# Pointer size (kernel/gfx/cursor.fi): side = 24 px * DPI scale * size step, clamped to 96; hotspot = header byte * side / 96.
RASTER, MAXPX, HW_FIT = 24, 96, 64
HOTSPOTS = {0: (8, 8), 2: (33, 10)}  # arrow, hand: design-grid hotspot in 1/96 units


def pointer(form, uisc, level):
    g = min(RASTER * uisc * level, MAXPX)
    hx, hy = HOTSPOTS[form]
    return "ptrcfg: pointer f=%d uisc=%d level=%d size=%d hx=%d hy=%d hw=%d ink=1" % (
        form, uisc, level, g, hx * g // 96, hy * g // 96, 1 if g <= HW_FIT else 0)


if __name__ == "__main__":
    for i, (sp, ac, nat, dev, k) in enumerate(CASES):
        print(case(i, sp, ac, nat, dev, k))
    print(e2e())
    print("ptrcfg: e2e hw=%d" % Ptr(200, 0, 1).wheel(1))
    print(e2e_accel(0, "mouse"))
    print(e2e_accel(1, "pad"))
    for uisc in (1, 2):
        for level in (1, 2, 3, 4):
            print(pointer(0, uisc, level))
            print(pointer(2, uisc, level))
