/* SPDX-License-Identifier: GPL-2.0-only */
/* Runs a program of the disk on the build host: turns the System V stack into
 * the argument block the kernel would have built at ARGS_BASE (`ulib`). */
    .set ARGS_BASE, 0x535FF000
    .set ENV_OFF, 2048
    .set SLOTS, 254

    .section .text
    .globl _start
_start:
    movq %rsp, %r15
    movq $9, %rax                   /* mmap */
    movq $ARGS_BASE, %rdi
    movq $8192, %rsi
    movq $3, %rdx                   /* read | write */
    movq $0x32, %r10                /* private | fixed | anonymous */
    movq $-1, %r8
    xorq %r9, %r9
    syscall
    movq (%r15), %rcx               /* argc */
    leaq 8(%r15), %rsi              /* argv */
    leaq 8(%rsi,%rcx,8), %rdx       /* envp */
    movq $ARGS_BASE, %rdi
    cmpq $SLOTS, %rcx
    jbe 1f
    movq $SLOTS, %rcx
1:  movq %rcx, (%rdi)
    xorq %rbx, %rbx
2:  cmpq %rcx, %rbx
    jae 3f
    movq (%rsi,%rbx,8), %rax
    movq %rax, 8(%rdi,%rbx,8)
    incq %rbx
    jmp 2b
3:  xorq %rbx, %rbx
4:  movq (%rdx,%rbx,8), %rax
    testq %rax, %rax
    je 5f
    cmpq $SLOTS, %rbx
    jae 5f
    movq %rax, ENV_OFF+8(%rdi,%rbx,8)
    incq %rbx
    jmp 4b
5:  movq %rbx, ENV_OFF(%rdi)
    andq $-16, %rsp
    call USER_ENTRY
    movq %rax, %rdi
    movq $60, %rax
    syscall

    .globl osum_panic
osum_panic:
    movq $60, %rax
    movq $70, %rdi
    syscall

    .section .note.GNU-stack,"",@progbits
