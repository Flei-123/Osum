#!/usr/bin/env python3
"""Power cut at every disk write: replay a blklogwrites log and check the ESP after each step.

usage: replay.py <disk-before.img> <write.log> <states-dir> <label=file>... <path>...
Labels name the known loader contents; each <path> is a loader file on the ESP that has to stay
one of them, and a counter file (loader.try) may only exist with a complete loader.nxt.
Keeps one disk image per distinct ESP state in <states-dir>. Exit code: 0 no violation, 1 else.
"""
import hashlib
import os
import shutil
import struct
import subprocess
import sys

MAGIC = 0x6A736677736872
DISCARD = 4
ESP_OFFSET = 1 << 20


def log_entries(path):
    with open(path, "rb") as log:
        magic, version, count, size = struct.unpack("<QQQI", log.read(28))
        if magic != MAGIC or version != 1:
            sys.exit("not a write log: " + path)
        log.seek(size)
        for _ in range(count):
            sector, sectors, flags, _data_len = struct.unpack("<QQQQ", log.read(size)[:32])
            if not sectors:
                continue
            length = sectors * size
            data = bytes(length) if flags & DISCARD else log.read(length)
            yield sector * size, data


def esp_read(image, name):
    run = subprocess.run(["mcopy", "-i", "%s@@%d" % (image, ESP_OFFSET), "::/" + name, "-"],
                         capture_output=True, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))
    return run.stdout if run.returncode == 0 else None


def label(data, known):
    if data is None:
        return "missing"
    return known.get(hashlib.sha256(data).hexdigest(), "damaged")


def esp_state(image, paths, known):
    state = [label(esp_read(image, p), known) for p in paths]
    counter = esp_read(image, "loader.try")
    state.append("unarmed" if counter is None else "tries=" + counter.decode("latin1").strip())
    state.append(label(esp_read(image, "loader.nxt"), known))
    return tuple(state)


def violation(state, paths):
    loaders, counter, candidate = state[:len(paths)], state[-2], state[-1]
    if any(x in ("missing", "damaged") for x in loaders):
        return True
    return counter != "unarmed" and candidate in ("missing", "damaged")


def main():
    before, log, states = sys.argv[1:4]
    known, paths = {}, []
    for arg in sys.argv[4:]:
        if "=" in arg:
            name, file = arg.split("=", 1)
            with open(file, "rb") as f:
                known[hashlib.sha256(f.read()).hexdigest()] = name
        else:
            paths.append(arg)
    os.makedirs(states, exist_ok=True)
    work = os.path.join(states, "work.img")
    shutil.copyfile(before, work)
    seen, cuts, bad = {}, 0, 0
    config = esp_read(work, "osboot.cfg")
    with open(work, "r+b", buffering=0) as disk:
        for offset, data in log_entries(log):
            disk.seek(offset)
            disk.write(data)
            if offset < ESP_OFFSET:
                continue
            cuts += 1
            state = esp_state(work, paths, known)
            broken = violation(state, paths) or esp_read(work, "osboot.cfg") != config
            bad += broken
            if state not in seen:
                name = "%s%02d.img" % ("bad" if broken else "state", len(seen))
                seen[state] = name
                subprocess.run(["cp", "--sparse=always", work, os.path.join(states, name)], check=True)
                print("state %s %s%s" % (name, " ".join(state), " VIOLATION" if broken else ""))
    os.remove(work)
    print("cuts=%d states=%d violations=%d" % (cuts, len(seen), bad))
    return 1 if bad or not cuts else 0


if __name__ == "__main__":
    sys.exit(main())
