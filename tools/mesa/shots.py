#!/usr/bin/env python3
import hashlib
import os
import struct
import subprocess
import sys
import time

HEADER_WORDS = 25
COLOR_ENTRY_BYTES = 12
PIXEL_BYTES = 4


def grab(display):
    return subprocess.run(["xwd", "-root", "-silent", "-display", display], capture_output=True, check=True).stdout


def decode(dump):
    fields = struct.unpack(">%dI" % HEADER_WORDS, dump[:HEADER_WORDS * 4])
    header_size, width, height, bytes_per_line, ncolors = fields[0], fields[4], fields[5], fields[12], fields[19]
    start = header_size + ncolors * COLOR_ENTRY_BYTES
    rows = []
    for y in range(height):
        line = dump[start + y * bytes_per_line:start + y * bytes_per_line + width * PIXEL_BYTES]
        rows.append(b"".join(line[x + 2:x + 3] + line[x + 1:x + 2] + line[x:x + 1] for x in range(0, len(line), PIXEL_BYTES)))
    return width, height, b"".join(rows)


def non_black(pixels):
    return sum(1 for i in range(0, len(pixels), 3) if pixels[i] or pixels[i + 1] or pixels[i + 2])


def differing(first, second):
    if len(first) != len(second):
        return -1
    return sum(1 for i in range(0, len(first), 3) if first[i:i + 3] != second[i:i + 3])


def write_ppm(path, width, height, pixels):
    with open(path, "wb") as handle:
        handle.write(b"P6\n%d %d\n255\n" % (width, height))
        handle.write(pixels)


def main():
    display, out_dir, count, interval = sys.argv[1], sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
    os.makedirs(out_dir, exist_ok=True)
    frames = []
    for index in range(count):
        width, height, pixels = decode(grab(display))
        write_ppm(os.path.join(out_dir, "shot%02d.ppm" % index), width, height, pixels)
        frames.append(pixels)
        print("MESAP shot %d %dx%d sha=%s nonblack=%d" % (index, width, height, hashlib.sha256(pixels).hexdigest()[:12], non_black(pixels)), flush=True)
        time.sleep(interval)
    distinct = len({hashlib.sha256(f).digest() for f in frames})
    changed = max(differing(frames[0], f) for f in frames[1:]) if len(frames) > 1 else 0
    print("MESAP shots distinct=%d max_changed_pixels=%d" % (distinct, changed), flush=True)


if __name__ == "__main__":
    main()
