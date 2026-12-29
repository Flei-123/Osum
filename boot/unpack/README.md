# boot/unpack

The product kernel on disk is compressed and unpacks itself, so two of them fit the boot partition of
installed devices and no boot loader has to know about it.

- `entry.s`: multiboot header, 32-bit entry, long mode for the inflater, back to 32-bit protected mode, jump to the
  kernel exactly as a multiboot loader would (eax, ebx untouched).
- `main.fi`: calls the boot loader's inflater (`boot/common/inflate.fi`) and checks the unpacked size.
- `anim.fi`: the inflater's progress hook, empty here.
- `unpack.ld`: flat layout, the gzip payload last.

Built by `tools/kernel/packkernel.py` from the linked kernel ELF (`tools/build-kernel.sh --product`). The stub runs inside
`kdata`, which the kernel's own prologue clears first. Gate: `tools/kernelpack/run.sh`.
