# Minimal multiboot1 kernel: proves osboot handed off by printing one line on COM1.
    .text
    .code32
    .align 4
    .long 0x1BADB002
    .long 0
    .long -0x1BADB002
    .globl _start
_start:
    mov $msg, %esi
    mov $0x3F8, %dx
1:  lodsb
    test %al, %al
    jz 2f
    out %al, %dx
    jmp 1b
2:  cli
    hlt
    jmp 2b
msg:
    .asciz "FAKE KERNEL UP\n"
