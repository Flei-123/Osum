# kernel/user/installer

Installer app (`/bin/installer`). `kernel/user/installer.fi` keeps `u_start` (the UI loop) and `main`; helpers live here.

- `insbase`: shared statics and constants.
- `insdisk`: disk discovery, hardware table, GPT/partition table building.
- `insptable`: disk table rows and shrink prompt.
- `insdual`: dual-boot build, device/edition/account names.
- `insacctbase`: shared state.
- `insacctio`: account I/O and encryption step (crypt passphrase, staging, wipe).
- `insstep`: install step engine (build status, ESP creation, copy, reasons).
- `insboot`: bootloader install (dual boot, ESP names, targets).
- `insrun`: install runs (`install_osum`, `run_install`, argument helpers).
- `insview`: scene builders for the choice/progress views.
- `inscrypt`: encryption widgets, recovery key, and the begin/end of an encrypted root for both install paths.

Gates: `install`, `bios`, `shrinkinst`, `rootmove` (encrypted install beside). Proof of the split: `disdiff.py` over `progdis` of old and new program (7746 functions identical).
