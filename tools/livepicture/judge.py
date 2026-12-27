#!/usr/bin/env python3
"""Checks the recording of sink.py in <dir>: decodable, keyframe on demand, last picture equals QEMU's own dump."""
import math
import os
import subprocess
import sys

MIN_PICTURES = 40  # letters are typed for four seconds
MIN_PSNR = 36.0


def verdict(good, text):
    print(("OK " if good else "BAD ") + text)


def read_ppm(path):
    data = open(path, "rb").read()
    parts = data.split(None, 4)[:4]
    width, height = int(parts[1]), int(parts[2])
    return width, height, data[-width * height * 3:]


def psnr(a, b):
    step = 7
    pairs = zip(a[::step], b[::step])
    mse = sum((x - y) ** 2 for x, y in pairs) / (len(a) / step)
    return 99.0 if mse == 0 else 10 * math.log10(255 * 255 / mse)


def sent_at(folder, message):
    for line in open(os.path.join(folder, "peer.log")):
        at, _, rest = line.strip().partition(" ")
        if rest == "SEND " + message:
            return float(at)
    return None


def main():
    folder = sys.argv[1]
    packets = [line.split() for line in open(os.path.join(folder, "packets.txt"))]
    verdict(len(packets) >= MIN_PICTURES, "%d pictures arrived (want %d)" % (len(packets), MIN_PICTURES))
    verdict(bool(packets) and packets[0][1] == "1", "the first picture is a keyframe")
    asked = sent_at(folder, "key")
    answered = [float(p[0]) - asked for p in packets if p[1] == "1" and asked and float(p[0]) >= asked]
    verdict(bool(answered) and answered[0] < 1.0, "a requested keyframe came after %s s" % (answered[:1] or "no"))
    last = os.path.join(folder, "last.ppm")
    run = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-i", os.path.join(folder, "video.h264"),
                          "-update", "1", "-f", "image2", last], capture_output=True, text=True)
    verdict(run.returncode == 0 and not run.stderr, "ffmpeg decodes the stream without a complaint %s" % run.stderr[:200])
    want, got = read_ppm(os.path.join(folder, "screen.ppm")), read_ppm(last)
    same_size = want[:2] == got[:2]
    quality = psnr(want[2], got[2]) if same_size else 0
    verdict(same_size and quality >= MIN_PSNR, "the last picture equals the guest screen (%dx%d, %.1f dB, want %.0f)" % (got[0], got[1], quality, MIN_PSNR))


if __name__ == "__main__":
    main()
