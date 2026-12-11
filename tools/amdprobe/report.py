#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Decode the klog lines of amdpci / amdprobe / amdpower (module/store/amd*.fi).

usage: report.py <klog.txt>     (klog.txt = `/bin/grep amd /proc/klog` from the device)
Register meanings and sources: docs/gpu/AMD-RENOIR-POWER.md.
"""
import re
import sys

LINE = re.compile(r"\b(amdpci|amdprobe|amdpower) ([A-Z]) ?(.*)$")
MESSAGES = {
    0x01: "TestMessage", 0x02: "GetSmuVersion", 0x03: "GetDriverIfVersion", 0x07: "AllowGfxOff",
    0x08: "DisallowGfxOff", 0x0B: "PowerDownVcn", 0x0C: "PowerUpVcn", 0x2A: "GetGfxclkFrequency",
    0x2B: "GetFclkFrequency", 0x2C: "GetMinGfxclkFrequency", 0x2D: "GetMaxGfxclkFrequency",
    0x30: "SetSoftMaxGfxClk", 0x31: "SetHardMinGfxClk", 0x3B: "PowerDownJpeg", 0x3C: "PowerUpJpeg",
}
RESPONSES = {
    0x01: "OK", 0xFF: "failed", 0xFE: "unknown message", 0xFD: "rejected (prerequisite)", 0xFC: "busy",
    0x100: "bus read failed (all-ones)", 0x101: "register layout does not match", 0x102: "SMU busy",
    0x103: "timeout (watchdog)", 0x104: "refused (not on the allow-list)", 0x105: "value out of range",
    0x106: "accepted, but the clock did not follow",
}
D_STATES = ["D0", "D1", "D2", "D3hot"]
GFXOFF = ["GFXOFF", "leaving GFXOFF", "not in GFXOFF", "entering GFXOFF"]
LINK_SPEEDS = {1: "2.5", 2: "5", 3: "8", 4: "16"}
MAILBOX_RESPONSES = {0x00, 0x01, 0xFC, 0xFD, 0xFE, 0xFF}
MSG_COUNT = 0x40
ATTACH = ["ok", "vendor is not AMD", "device id outside the Renoir family", "register BAR unusable", "mapping failed"]


def fields(text):
    return {k: int(v, 16) for k, v in re.findall(r"(\w+)=([0-9a-fA-F]+)", text)}


def parse(path):
    rows = []
    for raw in open(path, errors="replace"):
        m = LINE.search(raw)
        if m:
            rows.append((m.group(1), m.group(2), m.group(3).strip()))
    return rows


def name(msg):
    return MESSAGES.get(msg, "message 0x%02x" % msg)


def decode_pci(tag, f, text, out):
    if tag == "I":
        out.append("device %04x:%04x subsystem %04x:%04x class %06x" % (f["vd"] & 0xFFFF, f["vd"] >> 16, f["ss"] & 0xFFFF, f["ss"] >> 16, f["cc"] >> 8))
    if tag == "P":
        if f["at"] == 0:
            out.append("  %04x: no power-management capability, command 0x%04x" % (f["d"], f["cs"] & 0xFFFF))
            return
        pm = f["pm"]
        out.append("  %04x: D-state %s, PME enable %d, PME status %d, command 0x%04x (memory %s, bus master %s)" % (
            f["d"], D_STATES[pm & 3], (pm >> 8) & 1, (pm >> 15) & 1, f["cs"] & 0xFFFF,
            "on" if f["cs"] & 2 else "off", "on" if f["cs"] & 4 else "off"))
    if tag == "L":
        if f["at"] == 0:
            return
        lc, ls = f["lc"], f["ls"]
        out.append("  %04x: link max %s GT/s x%d, now %s GT/s x%d, ASPM enabled bits %d (1 L0s, 2 L1)" % (
            f["d"], LINK_SPEEDS.get(lc & 15, "?"), (lc >> 4) & 63, LINK_SPEEDS.get((ls >> 16) & 15, "?"), ((ls >> 20) & 63), ls & 3))
    if tag == "B":
        out.append("  %04x: BAR%d at 0x%x, %d KB%s" % (f["d"], f["n"], f["base"], f["sz"] // 1024, ", I/O" if f["fl"] & 1 else ""))


def decode_state(rows, out):
    """iGPU state lines (R, D, G, M, Q) of one amdprobe load."""
    q = {}
    for prefix, tag, text in rows:
        f = fields(text)
        if tag == "M":
            out.append("register BAR: %s (base 0x%x, %d KB)" % (ATTACH[f["rc"]] if f["rc"] < len(ATTACH) else "rc %d" % f["rc"], f["base"], f["sz"] // 1024))
        if tag == "R":
            plausible = f["msg"] < MSG_COUNT and f["rsp"] in MAILBOX_RESPONSES
            out.append("SMU mailbox: last message %s, response %d, argument 0x%x -> mailbox layout %s" % (
                name(f["msg"]), f["rsp"], f["arg"], "plausible" if plausible else "NOT plausible (offsets differ on this chip?)"))
        if tag == "D":
            out.append("display mailbox (separate, own numbering): message %d, response %d" % (f["msg"], f["rsp"]))
        if tag == "G":
            out.append("GFXOFF status %d (%s); same status in the PWR block: %d; %s" % (
                (f["go"] >> 1) & 3, GFXOFF[(f["go"] >> 1) & 3], (f["pw"] >> 1) & 3, temperature(f["th"])))
        if tag == "Q":
            q[f["m"]] = f
            out.append("query %s: %s, value 0x%x" % (name(f["m"]), RESPONSES.get(f["rsp"], f["rsp"]), f["val"]))
    return q


def temperature(raw):
    steps = (raw >> 21) & 0x7FF
    celsius = steps / 8.0 - (49 if raw & (1 << 19) else 0)
    return "die temperature %.1f C (raw 0x%08x)" % (celsius, raw)


def verdict(q, out):
    ok = lambda m: m in q and q[m]["rsp"] == 1
    if ok(0x02):
        v = q[0x02]["val"]
        out.append("SMU firmware %d.%d.%d.%d" % (v >> 24, (v >> 16) & 255, (v >> 8) & 255, v & 255))
    if ok(0x03):
        out.append("SMU interface version %d (Linux 6.12 expects 14)" % q[0x03]["val"])
    if ok(0x2A) and ok(0x2C) and ok(0x2D):
        cur, lo, hi = q[0x2A]["val"], q[0x2C]["val"], q[0x2D]["val"]
        out.append("GFXCLK %d MHz (limits %d..%d MHz), FCLK %s" % (cur, lo, hi, "%d MHz" % q[0x2B]["val"] if ok(0x2B) else "unknown"))
        if cur * 100 >= hi * 95:
            out.append("=> GFXCLK is at its maximum at idle: amdpwr-gfxlow is worth trying")
        elif cur * 100 <= lo * 110:
            out.append("=> GFXCLK already idles at its minimum: the GFX DPM is not the cause")
        else:
            out.append("=> GFXCLK is between its limits")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    rows = parse(sys.argv[1])
    out = []
    pci = [r for r in rows if r[0] in ("amdpci", "amdprobe") and r[1] in "IPLB"]
    for prefix, tag, text in pci:
        decode_pci(tag, fields(text), text, out)
    probe = [r for r in rows if r[0] == "amdprobe" and r[1] in "MRDGQ"]
    verdict(decode_state(probe, out), out)
    for prefix, tag, text in (r for r in rows if r[0] == "amdpower"):
        f = fields(text)
        if tag == "N":
            out.append("power action:" + text)
        if tag == "S":
            out.append("  send %s argument 0x%x" % (name(f["m"]), f["a"]))
        if tag == "A":
            out.append("    -> %s, value 0x%x" % (RESPONSES.get(f["rsp"], "response 0x%x" % f["rsp"]), f["val"]))
        if tag == "G":
            out.append("  GFXOFF status %d (%s); %s" % ((f["go"] >> 1) & 3, GFXOFF[(f["go"] >> 1) & 3], temperature(f["th"])))
        if tag == "Z":
            out.append("result: refused, the kernel booted less than two minutes ago" if "boot" in f else "result: %s" % RESPONSES.get(f["res"], "0x%x" % f["res"]))
    print("\n".join(out))


if __name__ == "__main__":
    main()
