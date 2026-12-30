#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by build-kernel.sh and every gate that links the kernel image itself. This is the only place
# that knows how the kernel is linked (ratchet: tools/kernellink/run.sh).
#
#   kernel_link SCRIPT PREFIX OUT ASMDIR KOBJ UOBJ [extra objects...]
#
# PREFIX is the compiler's symbol prefix ("_F0." / "_F1."); ASMDIR holds boot, isr, switch, smp, hv.
# KERNEL_USER_MOD overrides the module that provides user_start (old trees under comparison).
kernel_link() {
    local script=$1 p=$2 out=$3 asm=$4 kobj=$5 uobj=$6
    shift 6
    # The ring 3 program shares the image: only its entry point stays visible, so that it and the
    # kernel may both contain the same library module.
    objcopy --keep-global-symbol="${p}u_enter" "$uobj" || return 1
    ld -n -T "$script" \
        --defsym=KERNEL_MAIN="${p}kernel_main" \
        --defsym=KERNEL_TRAP="${p}trap__entry" \
        --defsym=KERNEL_SYSCALL="${p}sys__entry" \
        --defsym=KERNEL_TASK_MAIN="${p}tasks__main" \
        --defsym=KERNEL_USER_START="${p}${KERNEL_USER_MOD:-proccopy}__user_start" \
        --defsym=KERNEL_AP_MAIN="${p}smp__ap_main" \
        --defsym=USER_MAIN="${p}u_enter" \
        -o "$out" "$asm/boot.o" "$asm/isr.o" "$asm/switch.o" "$asm/smp.o" "$asm/hv.o" \
        "$kobj" "$uobj" "$@"
}
