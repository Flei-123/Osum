#!/usr/bin/env python3
"""THD+N of a captured mono-tone wav: tools/audio/thdn.py <file.wav> <tone_hz> -> prints `thdn_db=<n> level=<peak>`.

The active part is found by amplitude, 150 ms are cut at both ends (filter start-up, fade), and a 4-term
Blackman-Harris window keeps the analysis floor below -90 dB. Band: 20 Hz .. 20 kHz.
"""
import sys
import wave
import numpy as np

EDGE_SECONDS = 0.15
BAND_HI = 20000.0
FUND_BINS = 8
ACTIVE_LEVEL = 500


def main():
    w = wave.open(sys.argv[1])
    tone = float(sys.argv[2])
    rate, chans = w.getframerate(), w.getnchannels()
    pcm = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64)
    left = pcm[0::chans]
    active = np.nonzero(np.abs(left) > ACTIVE_LEVEL)[0]
    if len(active) < rate // 2:
        print("thdn_db=0 level=0")
        return 1
    edge = int(EDGE_SECONDS * rate)
    seg = left[active[0] + edge:active[-1] - edge]
    n = len(seg)
    k = 2 * np.pi * np.arange(n) / n
    win = 0.35875 - 0.48829 * np.cos(k) + 0.14128 * np.cos(2 * k) - 0.01168 * np.cos(3 * k)
    spec = np.abs(np.fft.rfft(seg * win)) ** 2
    freqs = np.fft.rfftfreq(n, 1.0 / rate)
    c = int(np.argmin(np.abs(freqs - tone)))
    carrier = spec[c - FUND_BINS:c + FUND_BINS + 1].sum()
    band = (freqs >= 20.0) & (freqs <= BAND_HI)
    rest = max(spec[band].sum() - carrier, 1e-30)
    print("thdn_db=%.1f level=%d" % (10 * np.log10(rest / carrier), int(np.abs(seg).max())))
    return 0


sys.exit(main())
