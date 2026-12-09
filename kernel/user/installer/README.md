# kernel/user/installer

Installer app (`/bin/installer`). `kernel/user/installer.fi` keeps `u_start` (the UI loop) and `main`; helpers live here.

- `insbase`: shared statics and constants.
- `insdisk`: disk discovery, hardware table, GPT/partition table building.
- `insacct`: account step (name/password validation, staging, restore).
- `insacctio`: account I/O and encryption step (crypt passphrase, staging, wipe).
- `insstep`: install step engine (build status, ESP creation, copy, reasons).
- `insboot`: bootloader install (dual boot, ESP names, targets).
- `insrun`: install runs (`install_osum`, `run_install`, argument helpers).
- `insview`: scene builders for the choice/progress views.

Gates: `install`, `bios`, `shrinkinst`. Proof of the split: `disdiff.py` over `progdis` of old and new program (7746 functions identical).
