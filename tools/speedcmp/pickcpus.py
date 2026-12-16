#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pick the quietest single shared-L3 (or NUMA) CPU domain with >= N CPUs."""
import glob
import os
import sys
import time

SAMPLE_SECS = 0.08


def parse_cpulist(text):
    cpus = []
    for part in text.strip().split(","):
        if not part:
            continue
        if "-" in part:
            lo, hi = part.split("-", 1)
            cpus.extend(range(int(lo), int(hi) + 1))
        else:
            cpus.append(int(part))
    return cpus


def collect_domains(pattern, allowed, need):
    seen = set()
    domains = []
    for path in sorted(glob.glob(pattern)):
        try:
            raw = open(path).read()
        except OSError:
            continue
        cpus = tuple(sorted(c for c in parse_cpulist(raw) if c in allowed))
        if len(cpus) >= need and cpus not in seen:
            seen.add(cpus)
            domains.append(cpus)
    return domains


def read_cpu_times():
    stats = {}
    with open("/proc/stat") as f:
        for line in f:
            if not line.startswith("cpu") or line.startswith("cpu "):
                continue
            parts = line.split()
            cid = int(parts[0][3:])
            nums = [int(x) for x in parts[1:]]
            idle = nums[3] + (nums[4] if len(nums) > 4 else 0)
            stats[cid] = (sum(nums) - idle, sum(nums))
    return stats


def domain_busy(cpus, t0, t1):
    busy = 0
    total = 0
    for c in cpus:
        if c in t0 and c in t1:
            busy += max(0, t1[c][0] - t0[c][0])
            total += max(0, t1[c][1] - t0[c][1])
    return (busy / total) if total > 0 else 1.0


def main():
    need = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    if need <= 0:
        return
    try:
        allowed = os.sched_getaffinity(0)
    except OSError:
        return
    # Shared L3 keeps spin-waiting vCPUs on one CCX instead of bouncing across Infinity Fabric.
    domains = collect_domains(
        "/sys/devices/system/cpu/cpu*/cache/index3/shared_cpu_list", allowed, need
    )
    if not domains:
        domains = collect_domains("/sys/devices/system/node/node*/cpulist", allowed, need)
    if not domains:
        return
    if len(domains) == 1:
        print(",".join(str(c) for c in domains[0]))
        return
    t0 = read_cpu_times()
    time.sleep(SAMPLE_SECS)
    t1 = read_cpu_times()
    best = min(domains, key=lambda d: (domain_busy(d, t0, t1), d[0]))
    print(",".join(str(c) for c in best))


if __name__ == "__main__":
    main()
