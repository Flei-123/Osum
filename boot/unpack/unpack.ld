/* SPDX-License-Identifier: GPL-2.0-only */
/* The load address comes from tools/kernel/packkernel.py (inside the kernel's kdata). */
ENTRY(unpack_start)

SECTIONS
{
    . = STUB_BASE;
    .stub : {
        *(.multiboot)
        *(.text .text.*)
        *(.rodata .rodata.*)
        *(.data .data.*)
        . = ALIGN(8);
        *(.payload)
    }
    .bss : ALIGN(4K) {
        *(.bss .bss.* COMMON)
        . = ALIGN(4K);
    }
    stub_end = .;
    /DISCARD/ : { *(.note*) *(.comment) *(.eh_frame*) }
}
