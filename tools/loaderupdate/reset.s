# Stand-in for a broken loader that crashes into a reset: one serial line, then ResetSystem.
    .text
    .globl efi_main
efi_main:
    sub $40, %rsp
    mov %rdx, %rbx
    lea msg(%rip), %rsi
    mov $0x3F8, %dx
1:  lodsb
    test %al, %al
    jz 2f
    out %al, %dx
    jmp 1b
2:  mov 88(%rbx), %rax          # EFI_SYSTEM_TABLE.RuntimeServices
    mov 104(%rax), %rax         # EFI_RUNTIME_SERVICES.ResetSystem
    xor %ecx, %ecx
    xor %edx, %edx
    xor %r8, %r8
    xor %r9, %r9
    call *%rax
3:  jmp 3b
msg:
    .asciz "STUB LOADER RESETS\n"
