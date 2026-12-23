# boot/uefi

osboot, the UEFI loader (PE32+ `BOOTX64.EFI`). Shares config/multiboot code with the BIOS
loader in `boot/common`. Built by `tools/bootloader/build.sh`.

- Entry: `entry.s` -> `main.fi` (`osboot_main`): open own volume (`volumes.fi` switches to
  another volume only when ours has no `/osboot.cfg`), read `/osboot.cfg`, register the
  firmware boot entry, look for an installation (stick) and Windows, pick an entry (hidden
  splash path or menu), load kernel + modules, ExitBootServices, hand off.
- `candidate.fi` — loader update on probation: `ota` stages `/loader.nxt` + `/loader.try`; the
  installed loader starts it (at most 2 counted tries, 180 s firmware watchdog) before it reads its
  own config, and boots itself when the candidate does not load, returns or was never confirmed.
  A boot through the candidate carries `ldr=next`. Contract: `lib/osboot/trialproto.fi`; gate
  `tools/loaderupdate`.
- `bootentry.fi` — Boot#### "OrientOS" + BootOrder (once, idempotent); from an internal ESP
  for the running osboot, never for USB/optical media. `nvvar.fi` (UEFI variables),
  `devpath.fi` (device-path helpers).
- `installed.fi` — live stick only: finds an installation on an internal GPT volume
  (`/osboot.cfg` with `kernel /EFI/<slug>/...` and `BOOTX64.EFI` next to it), registers that
  loader via `bootentry.fi` and adds the menu entry "Start installed OrientOS".
- `smbios.fi` — copies the SMBIOS entry point + structure table below 1 GiB and passes ` smbios=<hex>` to the kernel (`kernel/diag/hwid.fi from_loader`); gate `tools/hwid/ovmf.sh`.
- `winboot.fi` — finds `\EFI\Microsoft\Boot\bootmgfw.efi` on any volume and adds the menu
  entry "Windows". A hidden-menu config gets the menu forced with a 2 s countdown after a clean boot
  and 5 s when Windows is the only entry, a trial is armed or `/osboot.try` counted a try.
- `chain.fi` — registry of menu entries that chainload another EFI image (LoadImage/StartImage);
  used by `installed.fi` and `winboot.fi`.
- Gates: `tools/bootloader/run.sh` (gate bootloader), `tools/bootdev`, `tools/fastboot`,
  `tools/bootentry`.
- `trycount.fi` + `main.fi pick_entry` — A pending trial (default is not entry 1, `/osboot.try` below `LIMIT`) is booted on every restart, also when `winboot.scan` forced the menu; a key press opens the menu and a different choice gives the counted try back. Gate: `tools/abkernel`.
