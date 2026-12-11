#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Turns the klog lines of the pwrprobe module into package watts and decoded Zen registers.

usage: report.py <klog.txt> --tsc-hz N     (N = tsc_hz from /proc/cpus)

Input is the output of `grep pwrprobe /proc/klog` on the device, one or more loads.
"""
import argparse
import re

FIELD = re.compile(r"(\w+)=([0-9a-f]{16})")
LINE = re.compile(r"pwrprobe ([SPQRCT]) (.*)$")
COUNTER_MASK = 0xFFFFFFFF  # RAPL energy counters are 32 bits wide
ESU_SHIFT = 8
ESU_MASK = 0x1F
FID_MASK = 0xFF
DID_SHIFT = 8
DID_MASK = 0x3F
DID_UNIT = 8.0
FID_STEP_MHZ = 25.0
HWCR_CPB_DISABLE = 1 << 25
# C001_0296: per-CCR core C6 enable bits (CCR0, CCR1, CCR2)
CC6_ENABLE_BITS = (22, 14, 6)


def parse(path):
    """Returns one dict per load: values of all fields printed between two S lines."""
    loads = []
    for text in open(path, errors="replace"):
        m = LINE.search(text)
        if not m:
            continue
        if m.group(1) == "S":
            loads.append({})
        if not loads:
            continue
        prefix = "t_" if m.group(1) == "T" else ""
        for key, value in FIELD.findall(m.group(2)):
            loads[-1][prefix + key] = int(value, 16)
    return loads


def pstate_mhz(raw):
    did = (raw >> DID_SHIFT) & DID_MASK
    if did == 0:
        return 0.0
    return FID_STEP_MHZ * (raw & FID_MASK) / (did / DID_UNIT)


def describe_config(load):
    out = []
    for name in ("d0", "d1", "d2"):
        if name in load:
            out.append("%s=%.0f MHz%s" % (name, pstate_mhz(load[name]), "" if load[name] >> 63 else " (disabled)"))
    if "hw" in load:
        out.append("boost %s" % ("OFF" if load["hw"] & HWCR_CPB_DISABLE else "on"))
    if "cfg" in load:
        out.append("CC6 enable bits %s" % [(load["cfg"] >> b) & 1 for b in CC6_ENABLE_BITS])
    if "cst" in load:
        out.append("C-state I/O base %#x" % load["cst"])
    return ", ".join(out)


def report_spin(index, load, tsc_hz, joule):
    """The busy-core calibration: proves the counters react to load."""
    seconds = (load["t_tsc"] - load["tsc"]) / tsc_hz
    package = ((load["t_pkg"] - load["pkg"]) & COUNTER_MASK) * joule / seconds
    core = ((load["t_core"] - load["core"]) & COUNTER_MASK) * joule / seconds
    print("load %d busy spin %.1f s on one core: package %.2f W, that core %.2f W" % (index, seconds, package, core))


def report(loads, tsc_hz):
    esu = (loads[0]["unit"] >> ESU_SHIFT) & ESU_MASK if "unit" in loads[0] else 16
    joule = 1.0 / (1 << esu)
    print("energy unit 1/2^%d J" % esu)
    for i, load in enumerate(loads):
        seconds = load["tsc"] / tsc_hz
        print("load %d: uptime %.0f s, package since boot %.2f W" % (i, seconds, load["pkg"] * joule / seconds))
    for older, newer in zip(loads, loads[1:]):
        seconds = (newer["tsc"] - older["tsc"]) / tsc_hz
        energy = ((newer["pkg"] - older["pkg"]) & COUNTER_MASK) * joule
        print("interval %.0f s: package %.2f W" % (seconds, energy / seconds))
    for i, load in enumerate(loads):
        if "t_tsc" in load:
            report_spin(i, load, tsc_hz, joule)
    print(describe_config(loads[-1]))
    print("note: core energy belongs to whichever core ran the load; only the spin line (one load) compares it")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("klog")
    ap.add_argument("--tsc-hz", type=int, required=True)
    args = ap.parse_args()
    loads = parse(args.klog)
    if not loads:
        raise SystemExit("no pwrprobe S line in %s" % args.klog)
    report(loads, args.tsc_hz)


if __name__ == "__main__":
    main()
