#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Copies a program from the server to a device over the bridge, which also reaches devices in foreign networks.

  push.py DEVICE FILE TARGET      TARGET is replaced and becomes executable
"""
import base64
import gzip
import sys

from bridge import Bridge

TRIES = 4
CHUNK_BYTES = 24000  # base64 of it stays below the size of one bridge job

# applets are called through busybox: its shell does not find them by name on every image
JOIN = """B=/bin/busybox; i=0; t=%d; f=%s
while [ $i -lt $t ]; do n=$($B printf %%s.part%%02d $f $i); $B cat $n && $B rm $n; i=$((i+1)); done > $f.gz
$B gunzip -c $f.gz > $f && $B rm $f.gz && $B chmod 755 $f
"""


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


def exists(bridge, path):
    for _ in range(TRIES):
        reply = bridge.run("/bin/ls " + path)
        if reply.done:
            return reply.exit_code == 0
    raise SystemExit("the device does not answer")  # a lost answer is not a "no": that would send large copies again


def size_of(bridge, path):
    words = bridge.run("/bin/ls -la " + path).body.split()
    return next((int(w) for w in words if w.isdigit()), -1)


def main(device, source, target):
    data = open(source, "rb").read()
    bridge = Bridge(device=device)
    unpacks = exists(bridge, "/bin/busybox")
    sent = gzip.compress(data) if unpacks else data
    parts = [sent[i:i + CHUNK_BYTES] for i in range(0, len(sent), CHUNK_BYTES)]
    names = ["%s.part%02d" % (target, i) for i in range(len(parts))]
    for name, part in zip(names, parts):
        write(bridge, name, part)
    # a job may only have a few words, so the rest runs as a script
    if unpacks:
        script = JOIN % (len(parts), target)
    else:
        lines = ["/bin/cat %s %s %s" % (name, ">>" if i else ">", target) for i, name in enumerate(names)]
        lines += ["/bin/chmod 755 " + target] + ["/bin/rm " + name for name in names]
        script = "\n".join(lines) + "\n"
    write(bridge, target + ".sh", script.encode())
    must(bridge.run("%s %s.sh" % ("/bin/busybox sh" if unpacks else "/bin/sh", target), timeout=60), "assemble")
    bridge.run("/bin/rm %s.sh" % target)
    if size_of(bridge, target) != len(data):
        raise SystemExit("the copy has a different size")
    print("copied %d bytes in %d parts" % (len(data), len(parts)))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
