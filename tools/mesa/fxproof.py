#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judges whether Firefox draws on the GPU, from files read off a device with `cat`:
two copies of /proc/gpu taken while a page animates, and the fxlm.txt written by fxgpu.cfg.

usage: fxproof.py <gpu-before> <gpu-after> <fxlm.txt>    exit 0 proven, 1 not proven, 2 unreadable input
"""
import sys

# Below this share of the time the render engine is as busy as with a lone cursor blinking.
MIN_RENDER_PERCENT = 1.0


def read_pairs(path):
    pairs = {}
    with open(path, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            key, _, value = line.strip().partition(" ")
            pairs[key] = value
    return pairs


def delta(before, after, key):
    return int(after[key]) - int(before[key])


def render_percent(before, after):
    """With a Linux driver eng_n counts elapsed microseconds and eng_render busy ones (docs/PROC-GPU.md)."""
    elapsed = delta(before, after, "gpu0.eng_n")
    if elapsed <= 0:
        raise ValueError("the second /proc/gpu copy is not later than the first")
    return 100.0 * delta(before, after, "gpu0.eng_render") / elapsed


def compose_ms(before, after):
    frames = delta(before, after, "gpu0.comp_n")
    return delta(before, after, "gpu0.comp_us") / frames / 1000.0 if frames > 0 else None


def judge(before, after, firefox):
    percent = render_percent(before, after)
    frame = compose_ms(before, after)
    says_hardware = firefox.get("FXHARDWARE") == "yes"
    print(f"Firefox reports hardware drawing: {firefox.get('FXHARDWARE', 'no answer')}")
    print(f"GPU it names: {firefox.get('FXDESC', '-')}")
    print(f"render engine busy: {percent:.1f} % of the time")
    print(f"desktop composing time per frame: {'no frames' if frame is None else f'{frame:.2f} ms'}")
    if "gpu0.driver_heap_bytes" in after:
        print(f"driver kernel memory: {before.get('gpu0.driver_heap_bytes', '-')} -> {after['gpu0.driver_heap_bytes']} bytes")
    return says_hardware and percent >= MIN_RENDER_PERCENT


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        proven = judge(*(read_pairs(path) for path in argv[1:4]))
    except (OSError, KeyError, ValueError) as error:
        print(f"unreadable input: {error!r}", file=sys.stderr)
        return 2
    print("RESULT: Firefox draws on the GPU" if proven else "RESULT: not proven")
    return 0 if proven else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
