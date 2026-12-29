/* SPDX-License-Identifier: GPL-2.0-only */
/* Self-unpacking kernel image. KERNEL_BASE, KERNEL_ENTRY, FLAT_BYTES come from tools/kernel/packkernel.py. */
    .set MB_MAGIC, 0x1BADB002
    .set MB_FLAGS, 0x00000007
    .set CR0_PG_PE, 0x80000001
    .set CR4_PAE, 0x20
    .set EFER, 0xC0000080
    .set EFER_LME, 0x100
    .set HUGE_RW_PRESENT, 0x83
    .set SCRATCH_BYTES, 40 * 4096       /* inflate.SCRATCH_PAGES */
    .set COM1, 0x3F8

    .section .multiboot, "a"
    .align 4
    .long MB_MAGIC, MB_FLAGS, -(MB_MAGIC + MB_FLAGS)
    .long 0, 0, 0, 0, 0
    .long 0, 0, 0, 32                   /* linear graphics, any size, 32 bits per pixel */

    .section .text, "ax"
    .code32
    .globl unpack_start
unpack_start:
    cli
    cld
    movl $stack_top, %esp
    movl %eax, loader_magic
    movl %ebx, loader_info

    movl $pdpt + 3, pml4
    movl $pd + 3, pdpt
    movl $pd, %edi
    movl $HUGE_RW_PRESENT, %eax
    movl $512, %ecx
1:
    movl %eax, (%edi)
    addl $0x200000, %eax
    addl $8, %edi
    loop 1b

    movl %cr4, %eax
    orl  $CR4_PAE, %eax
    movl %eax, %cr4
    movl $pml4, %eax
    movl %eax, %cr3
    movl $EFER, %ecx
    rdmsr
    orl  $EFER_LME, %eax
    wrmsr
    movl %cr0, %eax
    orl  $CR0_PG_PE, %eax
    movl %eax, %cr0
    lgdt gdt_pointer
    ljmp $0x08, $long_mode

    .code64
long_mode:
    movl $0x10, %eax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss
    movl $payload, %edi
    movl $payload_end - payload, %esi
    movl $KERNEL_BASE, %edx
    movl $FLAT_BYTES, %ecx
    movl $scratch, %r8d
    call unpack_main
    testq %rax, %rax
    jz   damaged
    pushq $0x18
    pushq $protected_mode
    lretq

    .globl osum_panic                   /* a failed runtime check in the inflater ends here too */
osum_panic:
damaged:
    movl $damaged_text, %esi
    movw $COM1, %dx
2:
    lodsb
    testb %al, %al
    jz   3f
    outb %al, %dx
    jmp  2b
3:
    hlt
    jmp  3b

    .code32
protected_mode:
    movl %cr0, %eax
    andl $0x7fffffff, %eax
    movl %eax, %cr0
    movl $EFER, %ecx
    rdmsr
    andl $~EFER_LME, %eax
    wrmsr
    movl %cr4, %eax
    andl $~CR4_PAE, %eax
    movl %eax, %cr4
    xorl %eax, %eax
    movl %eax, %cr3
    movl loader_magic, %eax
    movl loader_info, %ebx
    movl $KERNEL_ENTRY, %ecx
    jmp  *%ecx

    .section .rodata, "a"
damaged_text:
    .asciz "osum: kernel image damaged\r\n"
    .align 8
gdt:
    .quad 0
    .quad 0x00AF9A000000FFFF            /* 0x08: 64-bit code */
    .quad 0x00CF92000000FFFF            /* 0x10: data */
    .quad 0x00CF9A000000FFFF            /* 0x18: 32-bit code */
gdt_pointer:
    .word . - gdt - 1
    .long gdt

    .section .payload, "a"
    .globl payload
payload:
    .incbin "payload.gz"
payload_end:

    .bss
    .align 4096
pml4:    .skip 4096
pdpt:    .skip 4096
pd:      .skip 4096
scratch: .skip SCRATCH_BYTES
    .skip 65536
stack_top:
loader_magic: .skip 4
loader_info:  .skip 4

    .section .note.GNU-stack, "", @progbits
