#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Copies a program from the server to a device over the bridge, which also reaches devices in foreign networks.

  push.py DEVICE FILE TARGET      TARGET is replaced and becomes executable
"""
import base64
import gzip
import sys
import time
from concurrent.futures import ThreadPoolExecutor

from bridge import Bridge

TRIES = 4
CHUNK_BYTES = 24000  # base64 of it stays below the size of one bridge job

# the device answers a job every second or so, but takes several at once
WRITERS = 8
# parts that one program of the device joins
JOINED = 50
JOIN_SECONDS = 60


def must(reply, what):
    if not reply.done or reply.exit_code != 0:
        raise SystemExit("%s: %s %s" % (what, reply.http, reply.text[:300]))
    return reply.body


def write(bridge, path, data):
    for _ in range(TRIES):
        reply = bridge.job("write", path, "b64:" + base64.b64encode(data).decode())
        if reply.http != 0:  # 0 = the bridge did not answer in time; writing a part twice does no harm
            break
    if reply.http != 200 or reply.refused:
        raise SystemExit("write %s: %s %s" % (path, reply.http, reply.text[:300]))


def listed(bridge, path):
    """The answer of ls. A lost answer is not a "no": that would send large copies again."""
    for _ in range(TRIES):
        reply = bridge.run("/bin/ls -la " + path)
        if reply.done:
            return reply
    raise SystemExit("the device does not answer")


def exists(bridge, path):
    return listed(bridge, path).exit_code == 0


def size_of(bridge, path):
    return next((int(w) for w in listed(bridge, path).body.split() if w.isdigit()), -1)


def join(bridge, script, shell):
    """Runs a script that removes itself at the end, so a lost answer does not leave it open whether it is through. Twice would be wrong: it appends."""
    reply = bridge.run("%s %s" % (shell, script), timeout=JOIN_SECONDS)
    if reply.http != 0:
        must(reply, "assemble")
        return
    end = time.monotonic() + JOIN_SECONDS
    while exists(bridge, script):
        if time.monotonic() > end:
            raise SystemExit("assemble: the script does not end")
        time.sleep(2)


def join_lines(names, target, packed):
    """Applets are called through busybox: its shell does not find them by name on every image."""
    tool = "/bin/busybox " if packed else "/bin/"
    whole = target + ".gz" if packed else target
    lines = []
    for i in range(0, len(names), JOINED):
        some = " ".join(names[i:i + JOINED])
        lines.append("%scat %s %s %s || exit 1" % (tool, some, ">>" if i else ">", whole))
        lines.append("%srm %s" % (tool, some))
    if packed:
        lines.append("{0}gunzip -c {1} > {2} && {0}rm {1}".format(tool, whole, target))
    return lines + ["%schmod 755 %s" % (tool, target)]


def scripts(lines):
    """A script must fit into one job as well."""
    text = ""
    for line in lines:
        if text and len(text) + len(line) >= CHUNK_BYTES:
            yield text
            text = ""
        text += line + "\n"
    yield text


def main(device, source, target):
    data = open(source, "rb").read()
    bridge = Bridge(device=device)
    unpacks = exists(bridge, "/bin/busybox")
    sent = gzip.compress(data) if unpacks else data
    parts = [sent[i:i + CHUNK_BYTES] for i in range(0, len(sent), CHUNK_BYTES)]
    names = ["%s.part%02d" % (target, i) for i in range(len(parts))]
    with ThreadPoolExecutor(WRITERS) as pool:
        list(pool.map(lambda name, part: write(bridge, name, part), names, parts))
    # a job may only have a few words, so the rest runs as a script
    for script in scripts(join_lines(names, target, unpacks)):
        name = target + ".sh"
        write(bridge, name, (script + "%srm %s\n" % ("/bin/busybox " if unpacks else "/bin/", name)).encode())
        join(bridge, name, "/bin/busybox sh" if unpacks else "/bin/sh")
    size = size_of(bridge, target)
    if size != len(data):
        raise SystemExit("the copy has %d bytes instead of %d" % (size, len(data)))
    print("copied %d bytes in %d parts" % (len(data), len(parts)))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
