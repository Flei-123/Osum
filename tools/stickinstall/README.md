# stickinstall

Boots the real stick image through OVMF (xHCI), drives the GUI installer on a SATA disk and boots the installed disk.

- Entry point: `STICK_IMG=<osum-usb.img> CASES="1 2 9 10" bash tools/stickinstall/run.sh` (run it through `bin/heavy`).
- Cases: 1/2 default entry whole disk / reinstall, 3/4 modfs entry, 6/7/8 unplugged stick, 9 second install over a finished one, 10 disk stall during the copy, 11 boot stick drops out during the copy and returns, 12/13 universal stick installs the typed account (no password / with password) and the installed disk is judged (accounts, autologin, installer entry, jarvisd), 14 counter-proof with `STICK_BEFORE_IMG`, 15 the same account check on a test stick (`STICK_PERSONAL_IMG`, root on the stick), 16 plain live boot of the universal stick (autologin root, jarvisd).
- Hardware knobs: `DISK_MIB` (target size, sparse), `MEM_MB`, `STICK_BPS` (stick throughput cap), `DISK_THROTTLE` (extra `-drive` throttling options).
- Stall knobs: `STALL_TARGET=disk|stick|unplug`, `STALL_S`, `STALL_AFTER_S`, `STALL_BPS` slow a device to a crawl while step 3 runs and release it later.
- Gate: `stickinstall` in `tools/qa/gates.tsv`; `setcmdline.py` rewrites the kernel command line in `osboot.cfg`.
- `target.sh` reads files from the installed Osum root partition (used by the account checks); `ACCOUNT_EXPECT=nopass|pass|old` selects the judgement per case.
- Network: the VMs keep QEMU's default NIC (MAC 52:54:00:12:34:56). jarvisd sends no enrollment token with that MAC (`kernel/app/jarvisd/jdenroll.fi`), so a universal stick tested here never enrolls into a real account; gate `enroll2` proves it.
