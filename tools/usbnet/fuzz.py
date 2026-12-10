#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Differential fuzz of the RNDIS bulk-IN walker (lib/usbnet/rndis.fi rx_walk) against an independent reference.

usage: fuzz.py <rxwalk-binary> [cases]
Generates Android-style aggregated transfers (several PACKET_MSG, indications, keepalives, empty and runt packets,
zero padding, cut-off tails, random corruption) and compares the frames the Firn walker extracts with the reference.
"""
import random
import struct
import subprocess
import sys

HDR = 44
MAX_FRAME = 9216


def msg(kind, body):
    return struct.pack("<II", kind, 8 + len(body)) + body


def packet(frame, doff=HDR - 8, pad=0):
    head = struct.pack("<IIII", 1, 0, doff, len(frame)) + bytes(HDR - 16)
    gap = bytes(max(0, doff + 8 - HDR))
    raw = head + gap + frame + bytes(pad)
    return struct.pack("<II", 1, len(raw)) + raw[8:]


def reference(t):
    frames = []
    corrupt = False
    off = 0
    n = len(t)
    while off < n:
        r = n - off
        kind = struct.unpack_from("<I", t, off)[0] if r >= 8 else 0
        length = struct.unpack_from("<I", t, off + 4)[0] if r >= 12 else 0
        if kind == 0 or length < 12 or length > r:
            if kind != 0:
                corrupt = True
            break
        if kind == 1 and length >= HDR:
            doff = struct.unpack_from("<I", t, off + 8)[0] + 8
            dlen = struct.unpack_from("<I", t, off + 12)[0]
            if doff >= HDR and doff + dlen <= length and 14 <= dlen <= MAX_FRAME:
                frames.append((off + doff, dlen))
        off += length
    return frames, corrupt


def rand_frame(rng):
    return bytes(rng.randrange(256) for _ in range(rng.choice([14, 60, 64, 1000, 1514, rng.randrange(14, 1515)])))


def rand_msg(rng):
    pick = rng.randrange(10)
    if pick < 5:
        return packet(rand_frame(rng), pad=rng.choice([0, 0, 2, 3, 4]))
    if pick == 5:
        return packet(b"")
    if pick == 6:
        return packet(bytes(rng.randrange(1, 14)))
    if pick == 7:
        return msg(7, struct.pack("<III", 0x4001000B, 0, 0) + bytes(rng.randrange(0, 8)))
    if pick == 8:
        return msg(8, struct.pack("<I", rng.randrange(1 << 32)))
    return packet(rand_frame(rng), doff=HDR - 8 + rng.choice([4, 8, 36]))


def mutate(rng, t):
    t = bytearray(t)
    how = rng.randrange(6)
    if how == 0 and t:
        del t[rng.randrange(len(t)):]
    elif how == 1:
        t += bytes(rng.randrange(1, 40))
    elif how == 2 and t:
        for _ in range(rng.randrange(1, 4)):
            t[rng.randrange(len(t))] = rng.randrange(256)
    elif how == 3 and len(t) >= 16:
        i = rng.randrange(0, len(t) - 3) & ~3
        t[i:i + 4] = struct.pack("<I", rng.choice([0, 0xFFFFFFFF, 0x7FFFFFFF, 1 << 31, rng.randrange(1 << 32)]))
    elif how == 4:
        t = bytearray(rng.randrange(256) for _ in range(rng.randrange(0, 200)))
    return bytes(t)


def make_case(rng):
    parts = [rand_msg(rng) for _ in range(rng.randrange(0, 12))]
    t = b"".join(parts)
    if rng.randrange(3) == 0:
        t = mutate(rng, t)
    return t


def run_walker(binary, cases):
    blob = b"".join(struct.pack("<I", len(c)) + c for c in cases)
    out = subprocess.run([binary], input=blob, capture_output=True, timeout=120)
    if out.returncode != 0:
        raise SystemExit("FAIL walker exit code %d" % out.returncode)
    results, cur = [], ([], False)
    for line in out.stdout.decode().splitlines():
        if line == "E":
            results.append(cur)
            cur = ([], False)
        elif line == "C":
            cur = (cur[0], True)
        else:
            _, o, l = line.split()
            cur[0].append((int(o), int(l)))
    return results


def clean_roundtrip(binary):
    frames = [rand_frame(random.Random(i)) for i in range(10)]
    t = b"".join(packet(f, pad=i % 4) for i, f in enumerate(frames)) + bytes(3)
    (got, corrupt), = run_walker(binary, [t])
    ok = not corrupt and len(got) == len(frames) and all(t[o:o + l] == f for (o, l), f in zip(got, frames))
    print(("OK   " if ok else "FAIL ") + "aggregated clean transfer with padding round-trips")
    return ok


def main():
    binary = sys.argv[1]
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 5000
    rng = random.Random(1203)
    cases = [make_case(rng) for _ in range(count)]
    cases += [b"", bytes(1), bytes(7), bytes(12), struct.pack("<II", 1, 0), struct.pack("<II", 1, 12)]
    got = run_walker(binary, cases)
    bad = [i for i, c in enumerate(cases) if got[i] != reference(c)]
    ok = clean_roundtrip(binary)
    print(("OK   " if not bad else "FAIL ") + "walker matches reference on %d transfers (%d differ)" % (len(cases), len(bad)))
    sys.exit(0 if ok and not bad else 1)


main()
