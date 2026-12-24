# Stand-in for a broken loader that hangs: only the firmware watchdog gets the machine back.
    .text
    .globl efi_main
efi_main:
    lea msg(%rip), %rsi
    mov $0x3F8, %dx
1:  lodsb
    test %al, %al
    jz 2f
    out %al, %dx
    jmp 1b
2:  jmp 2b
msg:
    .asciz "STUB LOADER HANGS\n"
