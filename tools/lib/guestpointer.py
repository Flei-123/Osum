#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The mouse state of a running guest, read from kernel memory through the QEMU monitor (`xp`).

WHY: `mouse_move` is relative and PS/2 takes 16 bytes at a time, so a driver that cannot see the pointer has to push it into
the corner blindly and pause 60 ms after every step: about 3 s per click.  With the kernel's own packet counter a step ends
when the guest has taken it.
"""
import os
import re
import subprocess
import time

STATE_SYMBOL = "kdata"
WORD = re.compile(r"0x([0-9a-f]{16})")


def _constant(path, name):
    with open(path, encoding="utf-8", errors="replace") as source:
        found = re.search(r"^const %s: u64 = (0x[0-9A-Fa-f]+)" % name, source.read(), re.M)
    return int(found.group(1), 16) if found else None


def _symbol(kernel_elf, name):
    listing = subprocess.run(["nm", kernel_elf], capture_output=True, text=True, check=False).stdout
    found = re.search(r"^([0-9a-f]+) \w %s$" % name, listing, re.M)
    return int(found.group(1), 16) if found else None


class GuestPointer:
    def __init__(self, ask, address, words):
        self.ask = ask
        self.address = address
        self.words = words

    def read(self):
        """(x, y, packets taken) or None when the monitor gave no usable answer."""
        values = [int(v, 16) for v in WORD.findall(self.ask("xp /%dgx 0x%x" % (self.words, self.address)))]
        if len(values) != self.words:
            return None
        return values[0], values[1], values[-1]

    def wait_taken(self, before, deadline):
        """Returns the new state once the guest has taken another packet; at the latest after `deadline` seconds."""
        end = time.time() + deadline
        while True:
            state = self.read()
            if state is None or state[2] != before[2] or time.time() >= end:
                return state


def attach(ask, root, kernel_elf):
    """GuestPointer for this kernel, or None if its mouse state cannot be found: the caller then drives blind."""
    try:
        kernel = os.path.join(root, "kernel")
        base = _symbol(kernel_elf, STATE_SYMBOL)
        block = _constant(os.path.join(kernel, "lib", "kstate", "ksio.fi"), "MOUSE_OFF")
        mouse = os.path.join(kernel, "drv", "hid", "ps2m.fi")
        x, y, packets = (_constant(mouse, name) for name in ("S_X", "S_Y", "S_PACKETS"))
    except OSError:
        return None
    if None in (base, block, x, y, packets) or y != x + 8 or packets <= y:
        return None
    pointer = GuestPointer(ask, base + block + x, (packets - x) // 8 + 1)
    return pointer if pointer.read() is not None else None
