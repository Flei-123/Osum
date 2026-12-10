# boot/uefi

osboot, the UEFI loader (PE32+ `BOOTX64.EFI`). Shares config/multiboot code with the BIOS
loader in `boot/common`. Built by `tools/bootloader/build.sh`.

- Entry: `entry.s` -> `main.fi` (`osboot_main`): open own volume, read `/osboot.cfg`
  (fallback `/limine.conf`), register the firmware boot entry, look for Windows, pick an
  entry (hidden splash path or menu), load kernel + modules, ExitBootServices, hand off.
- `bootentry.fi` — Boot#### "OrientOS" + BootOrder (once, never from USB/optical media);
  `nvvar.fi` (UEFI variables), `devpath.fi` (device-path helpers).
- `winboot.fi` — finds `\EFI\Microsoft\Boot\bootmgfw.efi` on any volume, adds the menu
  entry "Windows" and chainloads it via LoadImage/StartImage.
- Gates: `tools/bootloader/run.sh` (gate bootloader), `tools/bootdev`, `tools/fastboot`,
  `tools/bootentry`.
