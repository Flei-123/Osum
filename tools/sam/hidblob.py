#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Firmware state of a Surface Laptop 4 whose SAM UART is hidden from PCI, as guest memory images.

Usage: hidblob.py <outdir> hidden|off
Writes pnva.bin (the platform NVS region of tools/acpi/real/surface-laptop-4/DSDT) and cfg.bin (the UART's shadow
config space) and prints shell assignments for the physical addresses to load them at.
"""
import os
import struct
import sys

PNVA_ADDR = 0x96BA7018
PNVA_LEN = 0x2D9
UM00_OFFSET = 3376 // 8
UC00_OFFSET = 3432 // 8
CFG_ADDR = 0x96C00000
BAR0_ADDR = 0x96C10000
UART_MODE_HIDDEN = 2
UART_MODE_DISABLED = 0
INTEL_VENDOR = 0x8086
TGL_UART0_DEVICE = 0xA0A8
BAR_TYPE_64BIT = 0x4
CFG_SIZE = 4096
CFG_BAR0 = 0x10


def pnva(mode, cfg_addr):
    img = bytearray(PNVA_LEN)
    img[UM00_OFFSET] = mode
    struct.pack_into("<Q", img, UC00_OFFSET, cfg_addr)
    return bytes(img)


def config_space():
    cfg = bytearray(CFG_SIZE)
    struct.pack_into("<HH", cfg, 0, INTEL_VENDOR, TGL_UART0_DEVICE)
    struct.pack_into("<Q", cfg, CFG_BAR0, BAR0_ADDR | BAR_TYPE_64BIT)
    return bytes(cfg)


def main():
    outdir, case = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    if case == "hidden":
        image = pnva(UART_MODE_HIDDEN, CFG_ADDR)
    elif case == "off":
        image = pnva(UART_MODE_DISABLED, 0)
    else:
        sys.exit("case must be hidden or off")
    with open(os.path.join(outdir, "pnva.bin"), "wb") as f:
        f.write(image)
    with open(os.path.join(outdir, "cfg.bin"), "wb") as f:
        f.write(config_space())
    print(f"PNVA_ADDR={PNVA_ADDR:#x} CFG_ADDR={CFG_ADDR:#x} BAR0_ADDR={BAR0_ADDR:#x}")


main()
