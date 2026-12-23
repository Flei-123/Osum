/* SPDX-License-Identifier: GPL-2.0-only */
/* The far transfer into 32-bit code and the 32-bit blocks of the compat32 tests.
 * Offsets into `struct c32` (compat32.h): rsp64 0, entry 8, cs 12, arg0 16,
 * arg1 20, arg2 24, res 28, res2 32, stack 48..4144.
 */
    .text
    .code64
    .globl call32
call32:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    movq %rsp, 0(%rdi)
    movl %edi, %ebp
    leaq 4144(%rdi), %rsp
    /* A 64-bit process runs with null DS/ES, which 32-bit code cannot use. */
    movl $0x2b, %eax
    movl %eax, %ds
    movl %eax, %es
    movl 12(%rbp), %eax
    pushq %rax
    movl 8(%rbp), %eax
    pushq %rax
    lretq

    .globl ret64
ret64:
    movl %ebp, %ebp
    movq 0(%rbp), %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret

    .macro back
    ljmpl $0x33, $ret64
    .endm

    .code32
    .globl c32_read_gs
c32_read_gs:
    movl %gs:0, %eax
    movl %eax, 28(%ebp)
    back

/* arg0..2 are ebx, ecx, edx; res2 holds the call number. */
    .globl c32_int80
c32_int80:
    movl 32(%ebp), %eax
    movl 16(%ebp), %ebx
    movl 20(%ebp), %ecx
    movl 24(%ebp), %edx
    int $0x80
    movl %eax, 28(%ebp)
    back

/* res = 1 when gs:0 equals arg0 arg1 times in a row. */
    .globl c32_check_gs
c32_check_gs:
    movl 16(%ebp), %edx
    movl 20(%ebp), %ecx
    movl $1, 28(%ebp)
1:  cmpl %edx, %gs:0
    jne 2f
    decl %ecx
    jnz 1b
    back
2:  movl $0, 28(%ebp)
    back

/* Spins until the word at arg0 is nonzero, then returns gs:0 and CS. */
    .globl c32_wait_flag
c32_wait_flag:
    movl 16(%ebp), %eax
1:  pause
    cmpl $0, (%eax)
    je 1b
    movl %gs:0, %eax
    movl %eax, 28(%ebp)
    movl %cs, %eax
    movl %eax, 32(%ebp)
    back

/* Never returns by itself: only a signal handler gets the program out. */
    .globl c32_spin
c32_spin:
    pause
    jmp c32_spin

/* AMD runs `syscall` in compat mode (the kernel answers -ENOSYS), Intel raises #UD. */
    .globl c32_syscall
c32_syscall:
    movl $20, %eax
    syscall
    movl %eax, 28(%ebp)
    back

/* Position independent: it also runs as offset 0 of an LDT code segment. */
    .globl c32_far_block
c32_far_block:
    movl $0x5a5a, 28(%ebp)
    back
    .globl c32_far_block_end
c32_far_block_end:

    .section .note.GNU-stack, "", @progbits
