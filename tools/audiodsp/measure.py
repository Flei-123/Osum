#!/usr/bin/env python3
"""Measures the sample-rate converter (lib/audiodsp/resamp.fi, via the host driver) against the old mixer path.

usage: measure.py <resamp_cli> <workdir> [--check]
Prints `KEY value` lines (dB). With --check it also prints OK/FAIL lines against the limits in LIMITS and exits 1 on FAIL.
The reference "linear" is a bit-exact model of the previous kernel/drv/snd/mix.fi path: Q32 position, 2-point lerp.
"""
import subprocess
import struct
import sys
import numpy as np

AUDIO_BAND_HZ = 20000.0
TEST_SECONDS = 1.0
TRIM = 4000          # frames dropped at both ends (filter start-up, end silence)
AMPLITUDE = 0.7 * 32767.0   # -3 dBFS
FUND_BINS = 8        # bins around the tone counted as signal

# (case name, key) -> (comparison, limit in dB)
LIMITS = {
    "thdn_1k_44100_48000": ("<", -80.0),
    "thdn_10k_44100_48000": ("<", -80.0),
    "alias_12k_44100_48000": ("<", -75.0),
    "alias_15k_44100_48000": ("<", -75.0),
    "thdn_1k_48000_44100": ("<", -80.0),
    "alias_30k_96000_48000": ("<", -75.0),
    "flat_1k_44100_48000": (">", -0.05),
    "flat_19k_44100_48000": (">", -0.5),
    # Counter-proof: the model of the old linear path must stay clearly worse than the limits above.
    "linear_thdn_10k_44100_48000": (">", -30.0),
    "linear_alias_15k_44100_48000": (">", -30.0),
}


def blackman_harris(n):
    """4-term window, -92 dB sidelobes: np.blackman would leave a -65 dB leakage floor in every number."""
    k = 2 * np.pi * np.arange(n) / n
    return 0.35875 - 0.48829 * np.cos(k) + 0.14128 * np.cos(2 * k) - 0.01168 * np.cos(3 * k)


def run_cli(cli, work, in_hz, out_hz, pcm):
    src = f"{work}/in.raw"
    dst = f"{work}/out.raw"
    with open(src, "wb") as f:
        f.write(struct.pack("<II", in_hz, out_hz))
        f.write(pcm.astype("<i2").tobytes())
    subprocess.run([cli, src, dst], check=True)
    out = np.fromfile(dst, dtype="<i2")
    return out.reshape(-1, 2)[:, 0].astype(np.float64)


def linear_model(x, in_hz, out_hz):
    """Previous kernel path: Q32 step, two-point interpolation, truncating fraction multiply."""
    step = (in_hz << 32) // out_hz
    n_out = len(x) * out_hz // in_hz
    pos = np.arange(n_out, dtype=np.uint64) * np.uint64(step)
    idx = (pos >> np.uint64(32)).astype(np.int64)
    frac = (pos & np.uint64(0xFFFFFFFF)).astype(np.float64)
    nxt = np.minimum(idx + 1, len(x) - 1)
    return x[idx] + np.trunc((x[nxt] - x[idx]) * frac / 2 ** 32)


def tone(freq, in_hz):
    n = int(in_hz * TEST_SECONDS)
    # Exact bin-centred frequency of the OUTPUT analysis is not needed: the window below handles leakage.
    t = np.arange(n) / in_hz
    return np.round(AMPLITUDE * np.sin(2 * np.pi * freq * t))


def analyse(y, out_hz, freq):
    """Returns (thd+n dB below the carrier within 20 Hz..20 kHz, carrier gain dB vs input amplitude)."""
    y = y[TRIM:-TRIM]
    win = blackman_harris(len(y))
    spec = np.abs(np.fft.rfft(y * win)) ** 2
    freqs = np.fft.rfftfreq(len(y), 1.0 / out_hz)
    centre = int(np.argmin(np.abs(freqs - freq)))
    carrier = spec[centre - FUND_BINS:centre + FUND_BINS + 1].sum()
    band = (freqs >= 20.0) & (freqs <= AUDIO_BAND_HZ)
    rest = spec[band].sum() - carrier if freq <= AUDIO_BAND_HZ else spec[band].sum()
    rest = max(rest, 1e-30)
    amp = np.sqrt(4.0 * carrier / (len(y) * (win ** 2).sum()))
    gain_db = 20 * np.log10(max(amp, 1e-12) / AMPLITUDE)
    return 10 * np.log10(rest / carrier), gain_db


def measure(cli, work):
    res = {}
    cases = [
        ("1k", 1000.0, 44100, 48000, "thdn"),
        ("10k", 10000.0, 44100, 48000, "thdn"),
        ("15k", 15000.0, 44100, 48000, "alias"),
        ("12k", 12000.0, 44100, 48000, "alias"),
        ("19k", 19000.0, 44100, 48000, "thdn"),
        ("1k", 1000.0, 48000, 44100, "thdn"),
        ("30k", 30000.0, 96000, 48000, "alias"),
    ]
    for label, freq, in_hz, out_hz, kind in cases:
        x = tone(freq, in_hz)
        stereo = np.stack([x, x], axis=1)
        new = run_cli(cli, work, in_hz, out_hz, stereo)
        old = linear_model(x, in_hz, out_hz)
        alias_hz = abs(freq - out_hz * round(freq / out_hz)) if freq > out_hz / 2 else freq
        target = alias_hz if kind == "alias" and freq > out_hz / 2 else freq
        for tag, y in (("", new), ("linear_", old)):
            if kind == "alias" and freq > out_hz / 2:
                # The carrier folded onto `target`: count everything in band as error.
                spec_db, gain = analyse_folded(y, out_hz)
            else:
                spec_db, gain = analyse(y, out_hz, target)
            key = f"{kind}_{label}_{in_hz}_{out_hz}"
            res[tag + key] = spec_db
            if kind == "thdn":
                res[tag + f"flat_{label}_{in_hz}_{out_hz}"] = gain
    return res


def analyse_folded(y, out_hz):
    """Energy of an out-of-band input tone that leaks into the audible band, in dB relative to the tone."""
    y = y[TRIM:-TRIM]
    win = blackman_harris(len(y))
    spec = np.abs(np.fft.rfft(y * win)) ** 2
    freqs = np.fft.rfftfreq(len(y), 1.0 / out_hz)
    band = (freqs >= 20.0) & (freqs <= AUDIO_BAND_HZ)
    leak = max(spec[band].sum(), 1e-30)
    ref = AMPLITUDE ** 2 * len(y) * (win ** 2).sum() / 4.0
    return 10 * np.log10(leak / ref), 0.0


def main():
    cli, work = sys.argv[1], sys.argv[2]
    check = "--check" in sys.argv
    res = measure(cli, work)
    for key in sorted(res):
        print(f"{key} {res[key]:.2f}")
    if not check:
        return 0
    failed = 0
    for key, (op, limit) in LIMITS.items():
        v = res[key]
        good = v < limit if op == "<" else v > limit
        failed += 0 if good else 1
        print(f"{'OK  ' if good else 'FAIL'} {key} {v:.2f} dB {op} {limit}")
    return 1 if failed else 0


sys.exit(main())
