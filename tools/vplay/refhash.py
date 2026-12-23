# SPDX-License-Identifier: GPL-2.0-only
"""Expected picture hashes: ffmpeg decodes to yuv420p, this applies the player's colour conversion.

Usage: refhash.py <media file> <hostprobe output>  -> exit 0 if every "frame" line matches.
"""
import hashlib
import subprocess
import sys

import numpy as np

# (red from V, green from U, green from V, blue from U) in 8.8 fixed point, limited range.
BT601 = (409, 100, 208, 516)
BT709 = (459, 55, 136, 541)


def probe(path, key):
    cmd = ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=" + key,
           "-of", "csv=p=0", path]
    return subprocess.check_output(cmd).decode().strip().split("\n")[0].strip(",")


def to_argb(frame, w, h, coef):
    cw, ch = (w + 1) // 2, (h + 1) // 2
    y = frame[:w * h].reshape(h, w).astype(np.int32)
    u = frame[w * h:w * h + cw * ch].reshape(ch, cw).astype(np.int32) - 128
    v = frame[w * h + cw * ch:].reshape(ch, cw).astype(np.int32) - 128
    u = u.repeat(2, 0).repeat(2, 1)[:h, :w]
    v = v.repeat(2, 0).repeat(2, 1)[:h, :w]
    yy = (y - 16) * 298
    r = np.clip((yy + v * coef[0] + 128) >> 8, 0, 255)
    g = np.clip((yy - u * coef[1] - v * coef[2] + 128) >> 8, 0, 255)
    b = np.clip((yy + u * coef[3] + 128) >> 8, 0, 255)
    out = np.empty((h, w, 4), dtype=np.uint8)
    out[..., 0], out[..., 1], out[..., 2], out[..., 3] = b, g, r, 255
    return out


def reference(path):
    w, h = int(probe(path, "width")), int(probe(path, "height"))
    coef = BT709 if probe(path, "color_space") == "bt709" else BT601
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:v:0", "-fps_mode",
                                   "passthrough", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"])
    size = w * h + 2 * ((w + 1) // 2) * ((h + 1) // 2)
    data = np.frombuffer(raw, dtype=np.uint8)
    return [hashlib.sha256(to_argb(data[i:i + size], w, h, coef).tobytes()).hexdigest()
            for i in range(0, len(data) - size + 1, size)]


def main():
    want = reference(sys.argv[1])
    got = {}
    with open(sys.argv[2], errors="replace") as f:
        for line in f:
            part = line.split()
            if len(part) == 3 and part[0] in ("frame", "seek"):
                got[(part[0], int(part[1]))] = part[2]
    frames = {i: h for (kind, i), h in got.items() if kind == "frame"}
    bad = [i for i in range(len(want)) if frames.get(i) != want[i]]
    bad_seek = [i for (kind, i), h in got.items() if kind == "seek" and (i >= len(want) or h != want[i])]
    print("%d of %d frames equal, seek %s" % (len(want) - len(bad), len(want), "wrong" if bad_seek else "equal"))
    return 0 if want and not bad and not bad_seek and len(frames) == len(want) else 1


if __name__ == "__main__":
    sys.exit(main())
