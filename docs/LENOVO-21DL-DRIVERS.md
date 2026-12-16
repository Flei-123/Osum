# Lenovo ThinkBook 15 G4 ABA (21DL): missing drivers, state and design notes

Hardware ids: `reports/hw-lenovo-thinkbook15g4aba-21DL-windows-ids.txt` (knowledge base). Real tables: `tools/acpi/real/lenovo-21dl/`.
Everything below is untested on the device (it was offline); gates are QEMU / host oracles.

## USB (fixed)
- Fingerprint ELAN 04f3:0c4b (class ff, no driver) enumerated fine but `configure()` returned false for "no driver" (attach step 13, rc 0).
  `usbhot` treated that as a failed attach: retries, quarantine up to 24 s, rescan every ~25 s, each round resets the port and drops the slot.
  Now `usbbind.last_attach_driverless()` tells `usbhot.attach_port` to park the port at once (`port driverless ...`); only a real
  reconnect (connect-status change) gets up to 3 more tries (phone mode switch), the idle rescan never retries it.
  Gate: `bash tools/usbredir/run.sh driverless` (old kernel: 4 attach failures + quarantine line; new: 1 attempt, parked).
- Note: the klog line `port parked after repeated attach fail` is the quarantine message (`usbhot.quarantine`), not the park.

## Camera 04f2:b71f (fixed)
- `uvc bind ... 0x906` = step 9 (`ST_FAILED`), why 6 (`W_BANDWIDTH`): the setting armed from the descriptor numbers was smaller than the
  PROBE answer and the endpoint context only covered that setting. Now the context covers the largest setting of the endpoint
  (`usbuvc.context_setting`) and `uvgrab.fit_payload` moves up to the smallest setting that carries the answer (as Linux).
  Gate: `bash tools/uvc/qemu.sh widen` (old kernel: `usb: uvc failed: 6`).
- Unknown without the device: the real PROBE answer / alt table (read `/proc/usb` uvc lines after the next flash).

## Fn keys (VPC2004: kernel side done, consumers open)
- DSDT: `\_SB.PCI0.LPC0.EC0.VPC0` (`VPC2004`): EC query `_Q04` (when `ECOK()`) -> `Notify (VPC0, 0x80)`. `VPCW(1, cmd)` writes the EC
  register `VCMD`, `VPCR(1)` reads it back (the EC firmware clears it when done), `VPCR(0)` reads the answer `VDAT`. `LHK2019` (`HKDV`) has only `_STA`;
  its keys come through WMI `WMIU` (`_Q0F`/`_Q28`... set `PSD1`, `Notify (WMIU, 0xD0)`) -- not handled yet.
- `kernel/pwr/vpc.fi` (found by `_HID` in `acpiev`, Notify attribution in `handle_notify`): reads `VPCCMD_R_VPC1` (0x10) and `VPCCMD_R_VPC2` (0x1A) like
  Linux `ideapad_acpi_notify`, one event per set bit of the 16-bit word: 4 brightness (reads 0x12 / max 0x11 -> `blchain.set_percent`), 5 touchpad
  (reads 0x1B), 9 rfkill (0x23), 3 novo, 6 video mode, 7 camera, 8 mic mute, 11 F16, 13 WLAN. Keys are queued (`vpc.take_key`) and shown as `vpc` rows in `/proc/hotkeys`.
- Gate `tools/vpclenovo/run.sh` with the real DSDT (software EC + mailbox model `kernel/acpi/ecsimfw.fi`): 8 ok, counter-check `noec`.
- Open: a consumer for the key queue (hotkeyd/act bus actions for mic mute, touchpad toggle, rfkill, camera), bits 0-2 (special buttons, backlight power,
  keyboard backlight), the real bit assignment of the physical keys (device untested), the WMI keys.

## Bluetooth Realtek 0bda:4853 = RTL8852BU (protocol + image parser done, driver loop not)
- `lib/bt/realtek.fi`: chip match (`lmp_subver 0x8852`, `hci_rev 0xb`, `hci_ver 0xb`, USB), names `rtl_bt/rtl8852bu_fw.bin` / `_config.bin`,
  ROM version (0xFC6D), download fragments (0xFC20, 252 bytes, index 0..0x7f then 1.., last with bit 7). Oracle `tools/bt/oracle_realtek.fi`.
- `lib/bt/rtlpatch.fi`: RTBTCore v2 image parser (`btrtl_parse_section` / `rtlbt_parse_firmware_v2`): sections 1/2 always, 3 (security) only for key_id != 0,
  subsections of `eco == rom_version + 1` ordered by priority (equal priority reversed, as Linux), project id from the tail (20 = 8852B). Oracle
  `tools/bt/oracle_rtlpatch.fi` (synthetic image, 5 mutants). The real blob was only read with an independent Python walk (3 subsections eco 1/2/4,
  priority 15, 67065/62533/66184 bytes; second section opcode 8 empty) -- NOT yet run through the Firn parser.
- Firmware: `rtl_bt/rtl8852bu_fw.bin` pinned in `tools/usbimg/btfw.tsv` (sha256 cab2be47...50fd, Realtek licence entry `realtek-bluetooth-firmware`);
  `rtl8852bu_config.bin` does NOT exist in linux-firmware (404; Linux treats it as optional, `config_needed = false`), so nothing is pinned for it.
- Todo (Linux `btrtl_initialize` / `btrtl_download_firmware`): read local version (0x1001) -> match -> 0xFC6D -> key id (vendor 0xFC61 with
  `10 A4 AD 00 b0`, 3-byte answer) -> load image (+config when key_id == 0 and the file exists) -> `rtlpatch.parse_v2` -> fragments via
  `realtek.build_download` -> read local version again. Driver glue next to `kernel/drv/bt/btintel_drv.fi` (event-driven bulk pump, see `btpump`);
  USB model in `tools/usbredir/` (pattern `btintel.py`) for QEMU: answers 0x1001, 0xFC6D, 0xFC61, 0xFC20 and then a new local version.

## Card reader Genesys GL9750 17a0:9750 (not started)
- SDHCI PCI class 08:05; Linux `sdhci-pci-gli.c` quirks (GL9750: 1.8 V signalling and `gli_set_9750`, tuning, `SDHCI_QUIRK_*`). QEMU `sdhci-pci` for the base driver.

## iGPU 1002:15e7 energy (probe modules done, never run on the device)
- No driver: the GOP framebuffer is all there is, the SMU/GFX state is whatever the firmware left. Suspected cause of the ~25 W that the package RAPL does not see (unproven).
- Sources and the safe SMU messages: `docs/gpu/AMD-RENOIR-POWER.md`. Packages `amdpci`, `amdprobe` (read-only) and `amdpwr-*` (one write action each): `tools/amdprobe/README.md`, gate `amdprobe` (fake SMU on the host).
- Needed on the device: run the read-only probes; `amdpwr-gfxlow` only if GFXCLK idles at its maximum; compare `/proc/battery rate` before and after.
