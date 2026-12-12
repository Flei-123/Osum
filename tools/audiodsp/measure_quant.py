#!/usr/bin/env python3
"""Float -> 16-bit conversion (lib/audiodsp/quant.fi) against the old truncating conversion of lib/alsa/pcmtab.fi.

usage: measure_quant.py <quant_cli> <workdir> [--check]
Metric: harmonic distortion plus noise in the harmonic bins of a quiet 1 kHz tone (sum of harmonics 2..9, dB relative to the tone). Truncation
makes the error follow the signal, so harmonics stand out; dither spreads it into a flat floor.
"""
import subprocess
import sys
import numpy as np

RATE = 48000
SECONDS = 2
TONE_HZ = 1000.0
# level dBFS -> (limit for the new conversion, minimum for the old one = counter-proof); the dither floor
# (about -115 dBFS inside the counted bins) bounds the new value, so the limits shrink with the level.
LEVELS_DBFS = {-60.0: (-55.0, -50.0), -75.0: (-40.0, -30.0)}
FUND_BINS = 8
HARMONICS = range(2, 10)


def blackman_harris(n):
    k = 2 * np.pi * np.arange(n) / n
    return 0.35875 - 0.48829 * np.cos(k) + 0.14128 * np.cos(2 * k) - 0.01168 * np.cos(3 * k)


def harmonic_db(y):
    win = blackman_harris(len(y))
    spec = np.abs(np.fft.rfft(y * win)) ** 2
    freqs = np.fft.rfftfreq(len(y), 1.0 / RATE)

    def bins(f):
        c = int(np.argmin(np.abs(freqs - f)))
        return spec[c - FUND_BINS:c + FUND_BINS + 1].sum()
    return 10 * np.log10(sum(bins(TONE_HZ * h) for h in HARMONICS) / bins(TONE_HZ))


def convert_new(cli, work, x):
    src, dst = f"{work}/q.f32", f"{work}/q.s16"
    x.astype("<f4").tofile(src)
    subprocess.run([cli, src, dst], check=True)
    return np.fromfile(dst, dtype="<i2").astype(np.float64)


def convert_old(x):
    """lib/alsa/pcmtab.fi before the change: v * 32767, truncation toward zero."""
    return np.trunc(np.clip(x * 32767.0, -32768.0, 32767.0))


def main():
    cli, work = sys.argv[1], sys.argv[2]
    check = "--check" in sys.argv
    t = np.arange(RATE * SECONDS) / RATE
    failed = 0
    for level, (new_limit, old_floor) in LEVELS_DBFS.items():
        x = (10 ** (level / 20.0)) * np.sin(2 * np.pi * TONE_HZ * t + 0.3)
        new = harmonic_db(convert_new(cli, work, x))
        old = harmonic_db(convert_old(x))
        print(f"harm_{int(-level)}dbfs_new {new:.2f}")
        print(f"harm_{int(-level)}dbfs_old {old:.2f}")
        if check:
            good_new, good_old = new < new_limit, old > old_floor
            failed += (not good_new) + (not good_old)
            print(f"{'OK  ' if good_new else 'FAIL'} harm_{int(-level)}dbfs_new {new:.2f} dB < {new_limit}")
            print(f"{'OK  ' if good_old else 'FAIL'} harm_{int(-level)}dbfs_old {old:.2f} dB > {old_floor} (counter-proof)")
    return 1 if failed else 0


sys.exit(main())
