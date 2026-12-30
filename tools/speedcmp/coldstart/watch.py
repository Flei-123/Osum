#!/usr/bin/env python3
"""Sample QEMU's block statistics of the test disk at the guest's serial markers."""
import json
import os
import re
import socket
import sys
import time

MARKER = re.compile(rb"COLD (\w+) (begin|png|exit)\b")
FIELDS = ("rd_operations", "rd_bytes", "wr_operations", "wr_bytes")
POLL_SECONDS = 0.02


class Qmp:
    def __init__(self, path):
        while not os.path.exists(path):
            time.sleep(POLL_SECONDS)
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)
        self.stream = self.sock.makefile("rwb")
        self.stream.readline()
        self.call("qmp_capabilities")

    def call(self, command):
        self.stream.write(json.dumps({"execute": command}).encode() + b"\n")
        self.stream.flush()
        while True:
            reply = json.loads(self.stream.readline())
            if "return" in reply:
                return reply["return"]

    def disk_stats(self, device):
        for entry in self.call("query-blockstats"):
            if device in (entry.get("device"), entry.get("qdev")) or device in entry.get("qdev", ""):
                return {name: entry["stats"][name] for name in FIELDS}
        raise LookupError("no such block device: " + device)


def follow(serial_path):
    while not os.path.exists(serial_path):
        time.sleep(POLL_SECONDS)
    with open(serial_path, "rb") as serial:
        pending = b""
        while True:
            chunk = serial.read()
            if not chunk:
                time.sleep(POLL_SECONDS)
                continue
            lines = (pending + chunk).split(b"\n")
            pending = lines.pop()
            yield from lines


def main():
    qmp_path, serial_path, device, out_path = sys.argv[1:5]
    qmp = Qmp(qmp_path)
    samples = {}
    for line in follow(serial_path):
        if b"FX-END" in line:
            break
        found = MARKER.search(line)
        if not found:
            continue
        key = b" ".join(found.groups()).decode()
        samples[key] = qmp.disk_stats(device)
        samples[key]["load"] = os.getloadavg()[0]
        with open(out_path, "w") as out:
            json.dump(samples, out)


if __name__ == "__main__":
    try:
        main()
    except (ConnectionError, ValueError):
        # QEMU went away; the samples written so far stay on disk.
        sys.exit(0)
