# SPDX-License-Identifier: GPL-2.0-only
"""Read the freeze-soak lines (`soak.sh`) from a device's klog files over the bridge.

usage: python3 read_soak.py [--device BRIDGE_ID] [--file klog.1] [--last N]

After a freeze + power reset the previous boot is /var/log/klog.1 (the new boot is /var/log/klog).
Prints the start line(s) and the last N soak lines of the file, so the state right before the
silence (load, temperature, GPU counters, Wi-Fi phase) can be read without the frozen machine.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from bridge import Bridge  # noqa: E402

HP_BRIDGE_ID = "osum-13c1e04076bf"
LOG_DIR = "/var/log"
DEFAULT_LAST = 12
READ_TIMEOUT_S = 40


def soak_lines(device, name):
    reply = device.run("/bin/grep soak %s/%s" % (LOG_DIR, name), timeout=READ_TIMEOUT_S)
    if not reply.done:
        sys.exit("read_soak: no answer for %s (HTTP %s)" % (name, reply.http))
    return [line for line in str(reply.body).splitlines() if " soak" in line]


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--device", default=HP_BRIDGE_ID)
    parser.add_argument("--file", default="klog")
    parser.add_argument("--last", type=int, default=DEFAULT_LAST)
    args = parser.parse_args()
    lines = soak_lines(Bridge(device=args.device), args.file)
    if not lines:
        sys.exit("read_soak: no soak lines in %s/%s" % (LOG_DIR, args.file))
    for line in [l for l in lines if " soak start" in l or " soak end" in l]:
        print(line)
    print("--- last %d of %d soak lines" % (min(args.last, len(lines)), len(lines)))
    for line in lines[-args.last:]:
        print(line)


if __name__ == "__main__":
    main()
