# SPDX-License-Identifier: GPL-2.0-only
"""Feeds damaged files to the player's media core; any crash or hang is a failure.

Usage: fuzz.py <hostprobe> <out-dir> <variants per file> <media files...>
Variants are reproducible (seeded by file name and number); failing inputs stay in <out-dir>.
"""
import concurrent.futures
import os
import random
import subprocess
import sys
import zlib

TIMEOUT_S = 90
WORKERS = 4


def mutate(data, rng):
    kind = rng.randrange(6)
    out = bytearray(data)
    if kind == 0:
        return bytes(out[:rng.randrange(1, len(out))])
    if kind == 1:  # damage near the start, where containers keep their headers
        for _ in range(rng.randrange(1, 8)):
            out[rng.randrange(min(len(out), 1024))] = rng.randrange(256)
    elif kind == 2:  # damage near the end, where a trailing movie header lives
        for _ in range(rng.randrange(1, 16)):
            out[len(out) - 1 - rng.randrange(min(len(out), 4096))] = rng.randrange(256)
    elif kind == 3:
        for _ in range(rng.randrange(8, 200)):
            out[rng.randrange(len(out))] ^= 1 << rng.randrange(8)
    elif kind == 4:  # a size or offset field with an absurd value
        at = rng.randrange(max(1, min(len(out), 4096) - 4))
        out[at:at + 4] = rng.choice([b"\xff\xff\xff\xff", b"\x7f\xff\xff\xff", b"\0\0\0\0", b"\0\0\0\x01"])
    else:  # keep the magic, randomise the rest
        keep = min(rng.randrange(4, 64), len(out))  # subtitle inputs can be shorter than a header
        out[keep:] = rng.randbytes(len(out) - keep)
    return bytes(out)


def run_one(probe, out_dir, path, number):
    name = os.path.basename(path)
    rng = random.Random(zlib.crc32(name.encode()) * 1000 + number)
    with open(path, "rb") as f:
        data = f.read()
    case = os.path.join(out_dir, "%03d-%s" % (number, name))
    with open(case, "wb") as f:
        f.write(mutate(data, rng))
    with open(case, "rb") as f:
        try:
            rc = subprocess.run([probe], stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                timeout=TIMEOUT_S)
        except subprocess.TimeoutExpired:
            return case, "hang"
    if rc.returncode == 0:
        os.remove(case)
        return None
    return case, "exit %d %s" % (rc.returncode, rc.stderr.decode(errors="replace").strip()[:200])


def main():
    probe, out_dir, count, files = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4:]
    os.makedirs(out_dir, exist_ok=True)
    jobs = [(path, n) for path in files for n in range(count)]
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        results = pool.map(lambda j: run_one(probe, out_dir, j[0], j[1]), jobs)
        failures = [r for r in results if r]
    for case, why in failures:
        print("CRASH %s: %s" % (case, why))
    print("%d damaged files, %d failures" % (len(jobs), len(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
