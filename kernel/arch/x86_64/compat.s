/* SPDX-License-Identifier: GPL-2.0-only */
/* kernel/arch/x86_64/compat.s -- entry paths for 32-bit user code.
 * Included by isr.s (not assembled on its own): it shares isr.s's local
 * labels, above all the IRET instructions it has to recognise.
 */

    .section .text

/* `int $0x80`, the i386 system call gate (DPL 3, set up in idt.fi). */
    .globl isr128
isr128:
    pushq $0
    pushq $128
    jmp isr_common

/* `syscall` executed in compat mode. Only AMD gets here (Intel raises #UD).
 * The i386 ABI is int $0x80, so this answers -ENOSYS. No stack use: RSP is
 * still the user's, and SFMASK keeps interrupts off.
 */
    .globl cstar_entry
cstar_entry:
    movl $-38, %eax
    sysretl

/* `seg_load(rdi = ds | es << 16 | fs << 32 | gs << 48)`.
 * A selector can stop being valid at any time (another thread rewrites the
 * LDT), so every load may fault; the fault stub below then loads null.
 * GS is loaded behind `swapgs` so that the kernel's GS base survives; the
 * descriptor base ends up in KERNEL_GS_BASE, where the user's value lives.
 */
    .globl seg_load
seg_load:
    movq %rdi, %rax
.Lseg_ds:
    movw %ax, %ds
.Lseg_ds_done:
    shrq $16, %rax
.Lseg_es:
    movw %ax, %es
.Lseg_es_done:
    shrq $16, %rax
.Lseg_fs:
    movw %ax, %fs
.Lseg_fs_done:
    shrq $16, %rax
    pushfq
    cli
    swapgs
.Lseg_gs:
    movw %ax, %gs
.Lseg_gs_done:
    swapgs
    popfq
    ret

    .macro seg_fixup reg
.Lseg_\reg\()_fix:
    pushq %rax
    xorl %eax, %eax
    movw %ax, %\reg
    popq %rax
    jmp .Lseg_\reg\()_done
    .endm

    seg_fixup ds
    seg_fixup es
    seg_fixup fs
    seg_fixup gs

/* #NP, #SS and #GP come here first. Stack: vector, error, rip, cs, rflags,
 * rsp, ss. A fault in ring 0 is expected at two kinds of instruction:
 *
 *   * an IRET back to ring 3 whose frame is unusable (bad selector, stale
 *     LDT entry, non-canonical rip). It is turned into the same fault taken
 *     from ring 3, so the task gets SIGSEGV instead of the kernel dying.
 *     All general registers already hold the user's values at that point,
 *     and GS is already the user's.
 *   * a segment load in `seg_load`, which continues with a null selector.
 *
 * Everything else goes on to the common stub unchanged.
 */
    .macro on_fault_at label, handler
    leaq \label(%rip), %rax
    cmpq %rax, 24(%rsp)
    je \handler
    .endm

    .macro resume_at label
    leaq \label(%rip), %rax
    movq %rax, 24(%rsp)
    popq %rax
    addq $16, %rsp                  /* vector number and error code */
    iretq
    .endm

isr_segfault:
    testb $3, 24(%rsp)
    jnz isr_common
    pushq %rax
    on_fault_at iret_irq, .Liret_fault
    on_fault_at iret_nmi, .Liret_fault_nmi
    on_fault_at iret_context, .Liret_fault
    on_fault_at iret_syscall, .Liret_fault
    on_fault_at .Lseg_ds, .Lat_ds
    on_fault_at .Lseg_es, .Lat_es
    on_fault_at .Lseg_fs, .Lat_fs
    on_fault_at .Lseg_gs, .Lat_gs
    popq %rax
    jmp isr_common

.Lat_ds:
    resume_at .Lseg_ds_fix
.Lat_es:
    resume_at .Lseg_es_fix
.Lat_fs:
    resume_at .Lseg_fs_fix
.Lat_gs:
    resume_at .Lseg_gs_fix

/* Stack: rax, vector, error, rip, cs, rflags, rsp, ss. The frame the IRET
 * was reading still lies where the faulting rsp points; copy it over the
 * ring 0 frame and fall into the common stub as if ring 3 had faulted.
 */
    .macro take_iret_frame
    pushq %rbx
    movq 56(%rsp), %rax
    movq 0(%rax), %rbx
    movq %rbx, 32(%rsp)             /* rip */
    movq 8(%rax), %rbx
    movq %rbx, 40(%rsp)             /* cs */
    movq 16(%rax), %rbx
    movq %rbx, 48(%rsp)             /* rflags */
    movq 24(%rax), %rbx
    movq %rbx, 56(%rsp)             /* rsp */
    movq 32(%rax), %rbx
    movq %rbx, 64(%rsp)             /* ss */
    .endm

.Liret_fault:
    take_iret_frame
.Liret_resume:
    popq %rbx
    popq %rax
    jmp isr_common

/* The same from the NMI path, which runs on the IST stack: the fault may
 * switch tasks, so move to the task's kernel stack first (empty, because the
 * NMI came from ring 3). Nine words: rbx, rax and the seven of the frame.
 * A ring 0 target is a kernel bug and is reported where it stands.
 */
.Liret_fault_nmi:
    take_iret_frame
    testb $3, 40(%rsp)
    jz .Liret_resume
    swapgs
    movq %gs:CPU_KSTACK, %rax
    swapgs
    subq $72, %rax
    .irp off, 0, 8, 16, 24, 32, 40, 48, 56, 64
    movq \off(%rsp), %rbx
    movq %rbx, \off(%rax)
    .endr
    movq %rax, %rsp
    jmp .Liret_resume
