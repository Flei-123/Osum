# tools/hotkeyru

Gate: a Win+letter hotkey in the ru keyboard layout (code point above 255) must not panic the kernel.
Entry point: `run.sh` (needs `STICK_IMG`, optional `OLD_STICK_IMG` for the counter-proof).
Code under test: `say_hotkey` in `kernel/drv/hid/kbd.fi`.
