# tools/bootentry

Gate for osboot's dual-boot features (`boot/uefi/bootentry.fi`, `boot/uefi/winboot.fi`).

- `run.sh` — QEMU/OVMF gate with a writable VARS copy. No OrientOS image needed: it builds
  osboot, a fake multiboot kernel (`fakekernel.s`) and a fake `bootmgfw.efi` (`fakewin.s`)
  and puts them on tiny GPT/ESP disks (`lib.sh`).
  Cases: first boot registers Boot#### "OrientOS" first in BootOrder; second boot (fallback
  loader removed) starts through that entry and writes nothing; USB stick registers nothing;
  Windows menu (timeout keeps OrientOS, Down+Enter chainloads, also on the same ESP);
  counter-proofs with the old osboot (`BASE_REF`).
- `ovmfvars.py <vars.fd>` — prints BootOrder and every Boot#### (description, file path, HD node).

Run: `/root/jarvis/bin/heavy bash tools/bootentry/run.sh` (gate `bootentry` in tools/qa/gates.tsv).
