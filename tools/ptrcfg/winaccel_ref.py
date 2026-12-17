#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Independent reference for lib/ptraccel/winaccel.fi (Windows "Enhance pointer precision" ballistics).

Two views of the same curve: `gain_q8` repeats the kernel's integer steps (exact oracle for the kernel lines), `gain_float`
is the continuous model with the registry knees decoded from their raw bytes (sanity bound for the fixed point).
"""
import struct
import sys

# SmoothMouseXCurve / SmoothMouseYCurve of Windows 7+ at pointer speed 6/11, as stored in the registry (5 x 8 bytes,
# little endian, 16.16 fixed point in the low dword).
X_CURVE = bytes.fromhex("0000000000000000" "156e000000000000" "0040010000000000" "29dc030000000000" "0000280000000000")
Y_CURVE = bytes.fromhex("0000000000000000" "fd11010000000000" "0024040000000000" "00fc120000000000" "00c0bb0100000000")
REF_PPI = 157
REF_DPI = 1000
GAIN_ONE = 256


def knees(raw):
    return [struct.unpack_from("<I", raw, 8 * i)[0] for i in range(5)]


KX, KY = knees(X_CURVE), knees(Y_CURVE)


def velocity_q16(mag, rate_hz, dpi):
    return mag * rate_hz * 65536 // dpi


def curve_y_q16(v):
    seg = 0
    while seg < 3 and v >= KX[seg + 1]:
        seg += 1
    return KY[seg] + (v - KX[seg]) * (KY[seg + 1] - KY[seg]) // (KX[seg + 1] - KX[seg])


def gain_q8(mag, rate_hz, dpi, ppi=REF_PPI):
    if mag == 0 or rate_hz == 0 or dpi == 0 or ppi == 0:
        return GAIN_ONE
    v = velocity_q16(mag, rate_hz, dpi)
    if v == 0:
        return GAIN_ONE
    return curve_y_q16(v) * ppi * GAIN_ONE // (v * REF_DPI)


def gain_float(mag, rate_hz, dpi, ppi=REF_PPI):
    """Continuous model: counts/ms at 1000 dpi -> piecewise linear Y -> pixels per count."""
    v = mag * rate_hz / 1000.0 * (1000.0 / dpi)
    xs = [k / 65536.0 for k in KX]
    ys = [k / 65536.0 for k in KY]
    seg = 0
    while seg < 3 and v >= xs[seg + 1]:
        seg += 1
    y = ys[seg] + (v - xs[seg]) * (ys[seg + 1] - ys[seg]) / (xs[seg + 1] - xs[seg])
    return y * ppi / 1000.0 / v


CLASSES = [(125, 1000), (100, 500), (1000, 1000), (60, 800)]
MAG_MAX = 700


def table():
    """The lines tools/ptrcfg/winaccel_oracle.fi prints."""
    for rate, dpi in CLASSES:
        for mag in range(MAG_MAX + 1):
            yield "gain mag=%d rate=%d dpi=%d q8=%d" % (mag, rate, dpi, gain_q8(mag, rate, dpi))


def check():
    """Properties of the curve itself; prints one FAIL line per violation."""
    bad = 0
    for rate, dpi in CLASSES:
        prev = 0
        for mag in range(1, MAG_MAX + 1):
            q8 = gain_q8(mag, rate, dpi)
            exact = gain_float(mag, rate, dpi) * GAIN_ONE
            if abs(q8 - exact) > 1.5:
                print("FAIL fixed point drifts from the continuous model: mag=%d rate=%d dpi=%d q8=%d float=%.2f" % (mag, rate, dpi, q8, exact))
                bad += 1
            if q8 + 1 < prev:
                print("FAIL gain falls with speed: mag=%d rate=%d dpi=%d %d < %d" % (mag, rate, dpi, q8, prev))
                bad += 1
            prev = q8
    slow, fast = gain_q8(1, 125, 1000), gain_q8(400, 125, 1000)
    if not slow < GAIN_ONE < fast:
        print("FAIL curve does not cross 1.0 between slow and fast motion: %d .. %d" % (slow, fast))
        bad += 1
    return bad


if __name__ == "__main__":
    if "--table" in sys.argv:
        print("\n".join(table()))
    elif "--check" in sys.argv:
        sys.exit(1 if check() else 0)
    else:
        for m in (1, 2, 4, 8, 16, 32, 64, 127, 320, 400):
            print("mag=%d q8=%d float=%.4f" % (m, gain_q8(m, 125, 1000), gain_float(m, 125, 1000)))
