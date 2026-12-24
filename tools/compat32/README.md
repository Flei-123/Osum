# tools/compat32

Gate for 32-bit x86 user code (`kernel/arch/x86_64` segment files and `kernel/sys/compat32`).

    /root/jarvis/bin/heavy bash tools/compat32/run.sh

Static 64-bit musl programs that enter 32-bit code by far transfer, the way Wine does:
`t_c32seg.c` (TLS slots, LDT, int 0x80, arch_prctl), `t_c32switch.c` (preemption, threads, fork,
execve), `t_c32signal.c` (signals out of compat mode), `t_c32sec.c` (negative tests). `code32.S`
holds the transfer and the 32-bit blocks. Each program boots with 1 and with 4 CPUs.
