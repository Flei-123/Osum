#!/usr/bin/env python3
import hashlib
import os
import socket
import sys
import time

CONNECT_RETRIES = 20


def monitor_command(sock_path, command):
    conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    conn.settimeout(15)
    for _ in range(CONNECT_RETRIES):
        try:
            conn.connect(sock_path)
            break
        except OSError:
            time.sleep(0.5)
    conn.recv(4096)
    conn.sendall((command + "\n").encode())
    time.sleep(1.0)
    conn.close()


def read_ppm(path):
    with open(path, "rb") as handle:
        data = handle.read()
    fields = data.split(None, 4)
    if len(fields) < 5 or fields[0] != b"P6":
        return 0, 0, b""
    width, height = int(fields[1]), int(fields[2])
    return width, height, data[len(data) - width * height * 3:]


def non_black(pixels):
    return sum(1 for i in range(0, len(pixels), 3) if pixels[i] or pixels[i + 1] or pixels[i + 2])


def differing(first, second):
    if len(first) != len(second):
        return -1
    return sum(1 for i in range(0, len(first), 3) if first[i:i + 3] != second[i:i + 3])


def main():
    sock_path, out_dir, count, interval = sys.argv[1], sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
    os.makedirs(out_dir, exist_ok=True)
    frames = []
    for index in range(count):
        path = os.path.join(out_dir, "shot%02d.ppm" % index)
        monitor_command(sock_path, "screendump " + path)
        width, height, pixels = read_ppm(path)
        digest = hashlib.sha256(pixels).hexdigest()[:12]
        frames.append(pixels)
        print("MESAP shot %d %dx%d sha=%s nonblack=%d" % (index, width, height, digest, non_black(pixels)), flush=True)
        time.sleep(interval)
    distinct = len({hashlib.sha256(f).digest() for f in frames if f})
    changed = max((differing(frames[0], f) for f in frames[1:] if f), default=0)
    print("MESAP shots distinct=%d max_changed_pixels=%d" % (distinct, changed), flush=True)


if __name__ == "__main__":
    main()
