# tools/stickpull

Gate: pulling the boot stick (QEMU `device_del`) while the root lives on it must not hang the machine.
Entry point: `run.sh` (needs `STICK_IMG`, optional `OLD_STICK_IMG` for the counter-proof; `PRE_LAUNCH` and `LAUNCH_GAP_S` tune how much root I/O is in flight at the pull).
Code under test: `usbgone.fi` and `bot` in `kernel/usb/usb/usbbind.fi`, `warn_root_removed` in `kernel/block/wechsel.fi`.
