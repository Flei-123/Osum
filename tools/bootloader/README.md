# tools/bootloader

osboot (own UEFI/BIOS loader) build and gates; see docs/BOOTLOADER.md.

- `build.sh`, `build-ref.sh` (older commit with its own Firn pin, for counter-proofs), `build-bios.sh`, `biosinstall.py`, `mklogo.py`: loader binaries and BIOS stage install.
- `menucfg.py`: osboot.cfg parser/writer shared with `tools/usbimg`. `mkcfg.py` derives gate variants (timeout, menu, keywait, logo, entry count) from a stick's osboot.cfg.
- `run.sh`, `robust.sh`, `cfgsafe.sh` (damaged osboot.cfg: empty, cut off, no timeout, stray key; counter-proof with the loader of OLD_REF), `bios.sh`, `handoff.sh`, `bench.sh`, `phases.sh`: gates; `lib.sh` holds the shared QEMU helpers.
