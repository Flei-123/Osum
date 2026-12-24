#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Test tones of the sound gate and the judgement of the captured wav.

  tones.py make DIR        write one sine file per player, each with its own frequency
  tones.py check CAPTURE   print how many 100 ms windows of the capture hold each frequency (and the mixed pair)
"""
import os
import sys
import wave

import numpy as np

AMPLITUDE = 8000
# name: (frequency, rate, channels, sample format, seconds)
TONES = {
    "t440.raw": (440, 48000, 2, "s16le", 2.5),
    "t1000.raw": (1000, 44100, 1, "f32le", 3.0),
    "t1500.raw": (1500, 48000, 2, "s16le", 3.0),
    "t660.wav": (660, 44100, 2, "s16le", 2.5),
    "t880.wav": (880, 48000, 2, "s16le", 2.5),
    "t2000.raw": (2000, 32000, 2, "s24le", 2.5),
    "t330.raw": (330, 48000, 2, "s16le", 8.0),
}
SDL_HZ = 550
MIXED = (1000, 1500)
WINDOW_DIVISOR = 10  # 100 ms
# A full-scale sine of amplitude A has a normalised correlation of A / 2.
PRESENT = AMPLITUDE * 0.15


def samples(hz, rate, channels, fmt, seconds):
    t = np.arange(int(rate * seconds)) / rate
    mono = np.sin(2 * np.pi * hz * t) * AMPLITUDE
    frames = np.repeat(mono, channels)
    if fmt == "f32le":
        return (frames / 32768).astype("<f4").tobytes()
    if fmt == "s24le":
        wide = (frames.astype(np.int32) << 8).astype("<i4").tobytes()
        return b"".join(wide[i:i + 3] for i in range(0, len(wide), 4))
    return frames.astype("<i2").tobytes()


def make(out):
    os.makedirs(out, exist_ok=True)
    for name, (hz, rate, channels, fmt, seconds) in TONES.items():
        data = samples(hz, rate, channels, fmt, seconds)
        path = os.path.join(out, name)
        if name.endswith(".wav"):
            with wave.open(path, "wb") as handle:
                handle.setnchannels(channels)
                handle.setsampwidth(2)
                handle.setframerate(rate)
                handle.writeframes(data)
        else:
            with open(path, "wb") as handle:
                handle.write(data)


def check(path):
    with wave.open(path) as handle:
        rate, channels = handle.getframerate(), handle.getnchannels()
        raw = handle.readframes(handle.getnframes())
    left = np.frombuffer(raw, dtype="<i2")[0::channels].astype(np.float64)
    size = rate // WINDOW_DIVISOR
    count = len(left) // size
    print("capture windows=%d peak=%d" % (count, int(np.abs(left).max()) if len(left) else 0))
    if not count:
        return
    windows = left[:count * size].reshape(count, size)
    present = {}
    for hz in sorted({tone[0] for tone in TONES.values()} | {SDL_HZ}):
        probe = np.exp(-2j * np.pi * hz * np.arange(size) / rate)
        present[hz] = np.abs(windows @ probe) / size > PRESENT
        print("tone %d windows=%d" % (hz, int(present[hz].sum())))
    both = present[MIXED[0]] & present[MIXED[1]]
    print("mixed %d+%d windows=%d" % (MIXED[0], MIXED[1], int(both.sum())))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("make", "check"):
        raise SystemExit(__doc__)
    (make if sys.argv[1] == "make" else check)(sys.argv[2])
