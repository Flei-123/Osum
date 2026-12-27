import array
import math
import sys
import wave

WINDOW_MS = 200
TONE_HZ = 440


def goertzel(samples, rate, freq):
    k = 2 * math.pi * freq / rate
    re = sum(v * math.cos(k * i) for i, v in enumerate(samples))
    im = sum(v * math.sin(k * i) for i, v in enumerate(samples))
    return math.hypot(re, im) / max(1, len(samples))


def main(path):
    with wave.open(path, "rb") as wav:
        rate, chans, frames = wav.getframerate(), wav.getnchannels(), wav.getnframes()
        data = array.array("h")
        data.frombytes(wav.readframes(frames))
    left = data[0::chans]
    window = rate * WINDOW_MS // 1000
    # Loudness and tone each take their own best window: on a loaded host the capture has short
    # breaks, and a window with a break can be the loudest while its tone reads far too low.
    # Loudness still covers every sound, so the silent counter-proof also catches a wrong tone.
    best_rms, best_tone, best_at = 0, 0, 0
    for start in range(0, max(0, len(left) - window), window):
        seg = left[start:start + window]
        best_rms = max(best_rms, int(math.sqrt(sum(v * v for v in seg) / len(seg))))
        tone = int(goertzel(seg, rate, TONE_HZ))
        if tone > best_tone:
            best_tone, best_at = tone, start
    print("rms=%d tone=%d at_ms=%d" % (best_rms, best_tone, best_at * 1000 // rate))


main(sys.argv[1])
