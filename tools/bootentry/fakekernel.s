# Minimal multiboot1 kernel: proves osboot handed off by printing one line on COM1,
# followed by the multiboot cmdline so a gate can tell which config booted it.
# No stack is set up by multiboot, hence a macro instead of a call.
    .macro puts
1:  lodsb
    test %al, %al
    jz 2f
    out %al, %dx
    jmp 1b
2:
    .endm

    .text
    .code32
    .align 4
    .long 0x1BADB002
    .long 0
    .long -0x1BADB002
    .globl _start
_start:
    mov $0x3F8, %dx
    mov $msg, %esi
    puts
    testl $4, (%ebx)
    jz 3f
    mov 16(%ebx), %esi
    puts
3:  mov $nl, %esi
    puts
4:  cli
    hlt
    jmp 4b
msg:
    .asciz "FAKE KERNEL UP "
nl:
    .asciz "\n"
