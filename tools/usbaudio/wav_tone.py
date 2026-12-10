#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import struct
import sys

ACTIVE_LEVEL = 2000
RATE_OFFSET = 24


def load(path):
    data = open(path, "rb").read()
    at = data.find(b"data")
    if at < 0:
        return 0, []
    rate = struct.unpack_from("<I", data, RATE_OFFSET)[0]
    pcm = data[at + 8:]
    count = len(pcm) // 4
    return rate, [struct.unpack_from("<h", pcm, i * 4)[0] for i in range(count)]


def active_span(left):
    idx = [i for i, v in enumerate(left) if abs(v) > ACTIVE_LEVEL]
    if not idx:
        return 0, 0
    return idx[0], idx[-1]


def widest_gap(left, first, last):
    gap = widest = 0
    for v in left[first:last]:
        if abs(v) < 64:
            gap += 1
            widest = max(widest, gap)
        else:
            gap = 0
    return widest


def crossings(left, first, last):
    count = 0
    prev = 0
    for v in left[first:last]:
        sign = 1 if v > 0 else (-1 if v < 0 else 0)
        if sign != 0:
            if prev < 0 and sign > 0:
                count += 1
            prev = sign
    return count


def main():
    rate, left = load(sys.argv[1])
    first, last = active_span(left)
    if last <= first:
        print("frames", len(left), "active_ms", 0, "hz", 0, "peak", 0, "gap_ms", 0)
        return
    seconds = (last - first) / rate
    hz = crossings(left, first, last) / seconds
    peak = max(abs(v) for v in left[first:last])
    gap_ms = widest_gap(left, first, last) * 1000 // rate
    print("frames", len(left), "active_ms", int(seconds * 1000), "hz", int(hz), "peak", peak, "gap_ms", gap_ms)


main()
