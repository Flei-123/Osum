# tools/bootentry

Gate for osboot's dual-boot features (`boot/uefi/bootentry.fi`, `boot/uefi/winboot.fi`).

- `run.sh` — QEMU/OVMF gate with a writable VARS copy. No OrientOS image needed: it builds
  osboot, a fake multiboot kernel (`fakekernel.s`) and a fake `bootmgfw.efi` (`fakewin.s`)
  and puts them on tiny GPT/ESP disks (`lib.sh`).
  Cases: first boot registers Boot#### "OrientOS" first in BootOrder; second boot (fallback
  loader removed) starts through that entry and writes nothing; USB stick registers nothing;
  Windows menu (timeout keeps OrientOS; forced menu 2 s after a clean boot, 5 s with a trial, source check; Down+Enter chainloads, also on the same ESP);
  live stick + internal install (no `\EFI\BOOT` fallback): the stick registers the install
  once (second stick boot: present, no duplicate), the firmware then boots the install
  without the stick, the menu entry "Start installed OrientOS" chainloads it; a stick without
  an install writes nothing. Counter-proofs with old osboot builds (`BASE_REF`,
  `STICK_BASE_REF`). `fakekernel.s` prints its cmdline, so cases tell stick and install apart.
- `ovmfvars.py <vars.fd>` — prints BootOrder and every Boot#### (description, file path, HD node).

Run: `/root/jarvis/bin/heavy bash tools/bootentry/run.sh` (gate `bootentry` in tools/qa/gates.tsv).
