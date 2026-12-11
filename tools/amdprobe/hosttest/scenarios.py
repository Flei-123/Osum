#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs the compiled modules against the fake hardware (harness.c) and checks what they sent.

usage: scenarios.py <bindir>   (bindir holds one harness binary per module: amdprobe, amdpci, amdpwr-<action>)
Prints "  ok   <text>" / "  FAIL <text>" lines like the other gates; exit status 1 on any failure.
"""
import subprocess
import sys

MAX_LINE = 84  # klog cuts a message at about 88 characters
CLK_MIN, CLK_MAX = 0x190, 0x7D0
MAILBOX = {"16282", "16292", "1629a"}  # message, argument, response register (dword index, hex)
PROBE_QUERIES = [(0x02, 0), (0x03, 0), (0x2C, 0), (0x2D, 0), (0x2A, 0), (0x2B, 0), (0x01, 1)]

fails = 0


def report(cond, text):
    global fails
    print(("  ok   " if cond else "  FAIL ") + text)
    if not cond:
        fails += 1


def run(bindir, module, scenario, extra=()):
    out = subprocess.run([f"{bindir}/{module}", scenario, *extra], capture_output=True, text=True, timeout=120)
    klog = [l[5:] for l in out.stdout.splitlines() if l.startswith("KLOG ")]
    sent = [(int(l.split()[1], 16), int(l.split()[2], 16)) for l in out.stdout.splitlines() if l.startswith("SENT ")]
    changed = {l.split()[1] for l in out.stdout.splitlines() if l.startswith("CHANGED ")}
    return out.returncode, klog, sent, changed, out.stdout


def has(klog, needle):
    return any(needle in l for l in klog)


def check_untouched(klog, sent, changed, what):
    report(not sent and not changed, f"{what}: nothing sent, no register written")


def probe_scenarios(bindir):
    rc, klog, sent, changed, _ = run(bindir, "amdprobe", "ok")
    report(sent == PROBE_QUERIES, "amdprobe ok: exactly the seven query messages, in order")
    report(changed <= MAILBOX, f"amdprobe ok: only mailbox registers written ({sorted(changed)})")
    report(all(len(l) <= MAX_LINE for l in klog), "amdprobe ok: every klog line is at most %d characters" % MAX_LINE)
    report(has(klog, "Q m=02 rsp=001 val=00375400") and has(klog, "Q m=2c rsp=001 val=00000190"), "amdprobe ok: version and clock replies logged")
    report(has(klog, "P d=15e7 cs=00100007 at=48") and has(klog, "L d=15e7 at=50"), "amdprobe ok: PM and PCIe capability found")
    for name, code in (("busy", "102"), ("allones", "100"), ("layout", "101"), ("notemp", "101")):
        rc, klog, sent, changed, _ = run(bindir, "amdprobe", name)
        check_untouched(klog, sent, changed, f"amdprobe {name}")
        report(has(klog, f"Q m=02 rsp={code}") and not has(klog, "Q m=03"), f"amdprobe {name}: error {code} logged, no further query")
    rc, klog, sent, changed, _ = run(bindir, "amdprobe", "fresh")
    report(sent == PROBE_QUERIES, "amdprobe fresh mailbox (response 0, message 0): queries go out like Linux's first message")
    rc, klog, sent, changed, _ = run(bindir, "amdprobe", "timeout")
    report(sent == [(0x02, 0)] and has(klog, "Q m=02 rsp=103"), "amdprobe timeout: one message, watchdog ends it, nothing more sent")
    rc, klog, sent, changed, _ = run(bindir, "amdprobe", "wrongdev")
    check_untouched(klog, sent, changed, "amdprobe on a non-AMD device")
    report(has(klog, "M rc=01") and not has(klog, " R msg="), "amdprobe on a non-AMD device: attach refused, no register read")


def pci_scenarios(bindir):
    rc, klog, sent, changed, _ = run(bindir, "amdpci", "ok")
    report(not sent and not changed, "amdpci: reads config space only")
    report(has(klog, "amdpci I vd=15e71002") and has(klog, "pm=00000000"), "amdpci: id and PM state logged")


def act(bindir, action, scenario, expect_sent, expect_res, what, extra=()):
    rc, klog, sent, changed, _ = run(bindir, f"amdpwr-{action}", scenario, extra)
    report(sent == expect_sent, f"{what}: messages {[(hex(m), hex(a)) for m, a in sent]} == expected")
    if expect_res is not None:
        report(has(klog, f"Z res={expect_res}"), f"{what}: result res={expect_res}")
    return klog, changed


def write_scenarios(bindir):
    q = lambda m, a=0: (m, a)
    low = [q(0x2C), q(0x2A), q(0x31, CLK_MIN), q(0x30, CLK_MIN), q(0x2A)]
    klog, changed = act(bindir, "gfxlow", "ok", low, "001", "gfxlow ok")
    report(changed <= MAILBOX, "gfxlow ok: only mailbox registers written")
    report(has(klog, "A m=2a rsp=001 val=00000190"), "gfxlow ok: clock read back at the minimum")
    report(all(len(l) <= MAX_LINE for l in klog), "gfxlow ok: every klog line is at most %d characters" % MAX_LINE)
    act(bindir, "gfxlow", "noeffect", low, "106", "gfxlow with a clock that does not follow")
    act(bindir, "gfxlow", "badclk", [q(0x2C)], "105", "gfxlow with an implausible minimum clock")
    act(bindir, "gfxlow", "fail", [q(0x2C), q(0x2A), q(0x31, CLK_MIN)], "0ff", "gfxlow when SetHardMin fails: stops before SetSoftMax")
    act(bindir, "gfxlow", "timeout", [q(0x2C)], "103", "gfxlow with a silent SMU: watchdog")
    for name, res in (("busy", "102"), ("allones", "100"), ("layout", "101"), ("notemp", "101")):
        klog, changed = act(bindir, "gfxlow", name, [], res, f"gfxlow {name}")
        report(not changed, f"gfxlow {name}: no register written")
    klog, changed = act(bindir, "gfxlow", "young", [], None, "gfxlow in the first minutes after boot")
    report(has(klog, "Z boot=1") and not changed and not has(klog, " M rc="), "gfxlow young: refused before touching any device")
    klog, changed = act(bindir, "gfxlow", "wrongdev", [], None, "gfxlow on a non-AMD device")
    report(has(klog, "M rc=01") and not changed, "gfxlow wrongdev: attach refused")
    act(bindir, "gfxauto", "ok", [q(0x2C), q(0x2D), q(0x31, CLK_MIN), q(0x30, CLK_MAX), q(0x2A)], "001", "gfxauto ok")
    act(bindir, "vcnjpeg", "ok", [q(0x0B), q(0x3B)], "001", "vcnjpeg ok")
    act(bindir, "vcnjpeg", "reject", [q(0x0B), q(0x3B)], "001", "vcnjpeg when the SMU says prerequisite (already gated)")
    act(bindir, "vcnup", "ok", [q(0x0C), q(0x3C)], "001", "vcnup ok")
    act(bindir, "gfxoff", "ok", [q(0x07)], "001", "gfxoff ok")
    klog, _ = act(bindir, "gfxon", "gfxoff0", [q(0x08)], "001", "gfxon waits for status 2")
    report(has(klog, "G go=00000000") and has(klog, "G go=00000004"), "gfxon: status 0 before, 2 after")
    act(bindir, "gfxon", "gfxon_stuck", [q(0x08)], "103", "gfxon with a status that never reaches 2: 500 ms watchdog")
    for action in ("gfxlow", "gfxauto", "vcnjpeg", "vcnup", "gfxoff", "gfxon"):
        _, _, plain_sent, _, _ = run(bindir, f"amdpwr-{action}", "ok")
        rc, klog, sent, changed, text = run(bindir, f"amdpwr-{action}", "ok", ("refuse",))
        report(rc == 0 and "NOT-REFUSED" not in text and sent == plain_sent,
               f"amdpwr-{action}: PowerUpGfx, resets, DRAM-address and table messages stay refused and unsent")


def main():
    bindir = sys.argv[1]
    probe_scenarios(bindir)
    pci_scenarios(bindir)
    write_scenarios(bindir)
    print(f"SCENARIOS: {fails} failed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
