# SPDX-License-Identifier: GPL-2.0-only
# Certus links std.dynlib for its optional GPU path. A static OrientOS program has no dynamic loader, so every
# library load fails (0) and Certus stays on the CPU renderer.
    .text
    .globl dlopen, dlsym, dlclose
dlopen:
dlsym:
    xor %eax, %eax
    ret
dlclose:
    or $-1, %eax
    ret
