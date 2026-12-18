#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Checks the GPU details grid of the task manager performance page from its serial report.

Usage: gpucheck.py <serial.txt>      exit 0 = page claims nothing false
Rules (an all-"--" page without /proc/gpu is accepted): five values (utilization, memory, frames/s, frame time, adapter); no value 0; no kernel source = "--" for the
utilization; a framebuffer shows ONE value (no "used / total" ratio, which would read as a full memory);
the adapter is a real name, not the kernel tag "fb"; the frame rate label says "/s";
context switches stay "--" without a kernel counter.
"""
import re
import sys

ZERO = ("0", "0 B", "0%", "0,0 %")


def gpu_stats(lines):
    sel, got = None, {}
    for line in lines:
        m = re.match(r"taskmgr: perf sel=(\d+) ", line)
        if m:
            sel = int(m.group(1))
            got.setdefault(sel, [])
            continue
        m = re.match(r"taskmgr: perf stat (\d+) lab=(.*) val=(.*)$", line)
        if m and sel is not None:
            got[sel].append((m.group(2).strip(), m.group(3).strip()))
    return got


def verdict(got):
    gpu = got.get(4, [])
    if len(gpu) != 5:
        return "expected 5 GPU values, got %d" % len(gpu)
    (_, util), (mem_label, mem), (fps_label, fps), (_, frame_time), (_, adapter) = gpu
    if adapter == "--" and mem == "--" and fps == "--" and util == "--" and frame_time == "--":
        # The toolbench boots with `noproc`: no /proc/gpu, so the page must say "--" everywhere, never invent a value.
        return switches_verdict(got)
    if any(v.strip() in ZERO for _, v in gpu):
        return "a value is 0 instead of --"
    if util != "--":
        return "utilization %r without a kernel source" % util
    if adapter in ("fb", "--", ""):
        return "adapter %r is not a real name" % adapter
    if not fps_label.endswith("/s"):
        return "frame label %r has no /s" % fps_label
    if "/" in mem and ("ramebuffer" in mem_label):
        return "framebuffer shown as a ratio: %r" % mem
    if mem != "--" and mem.startswith("0 "):
        return "memory %r" % mem
    return switches_verdict(got)


def switches_verdict(got):
    # Older rule of the same page: no kernel counter for context switches = "--", never a made-up number.
    sw = [v for lab, v in got.get(0, []) if "switches" in lab or "Kontext" in lab]
    if not sw or any(v != "--" for v in sw):
        return "context switch values %r are not all --" % sw
    return ""


def main():
    got = gpu_stats(open(sys.argv[1], "rb").read().decode("latin1").splitlines())
    why = verdict(got)
    print("gpu=%s" % got.get(4, []))
    if why:
        print("RED: " + why)
    return 1 if why else 0


if __name__ == "__main__":
    sys.exit(main())
