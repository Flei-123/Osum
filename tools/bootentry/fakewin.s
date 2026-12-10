# Stand-in for \EFI\Microsoft\Boot\bootmgfw.efi: prints one line on COM1, then halts.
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
2:  hlt
    jmp 2b
msg:
    .asciz "FAKE BOOTMGFW STARTED\n"
