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

## Fn keys (not done)
- DSDT: `\_SB.PCI0.LPC0.EC0.VPC0` (`VPC2004`): `_Q04` (when `ECOK()`) does `Notify (VPC0, 0x80)`; the key bits are read with
  `VPCR(1)` (= EC `VCMD`) and `VPCR(2)` (= `VDAT`), written with `VPCW`. `LHK2019` (`HKDV`) has only `_STA` (present when OSTN >= 0x10);
  its keys come through WMI `WMIU` (`PNP0C14`, `_Q0F`/`_Q28`... set `PSD1`, then `Notify (WMIU, 0xD0)`).
- Needed: EC query dispatch for `_Q04`, a `VPC0` Notify handler in `kernel/acpi/amlev.fi` reading VPCR(1)/(2) like Linux
  `ideapad-laptop.c` (`ideapad_acpi_notify`), mapping bits to brightness / mic mute / airplane / touchpad (`kernel/pwr/hotkeys.fi` has actions
  for brightness only). Test: AML gate (`tools/aml/run.sh`) with this DSDT and `ecsim`.

## Bluetooth Realtek 0bda:4853 = RTL8852BU (library done, driver not)
- `lib/bt/realtek.fi`: chip match (`lmp_subver 0x8852`, `hci_rev 0xb`, `hci_ver 0xb`, USB), names `rtl_bt/rtl8852bu_fw.bin` / `_config.bin`,
  ROM version (0xFC6D), download fragments (0xFC20, 252 bytes, index 0..0x7f then 1.., last with bit 7). Oracle `tools/bt/oracle_realtek.fi`.
- Todo (Linux `btrtl_initialize` / `btrtl_download_firmware`): read local version (0x1001) -> match -> 0xFC6D -> optional chip type
  (0xFC61 for some ids) -> load image + config (config appended to the image) -> RTBTCore v2 parse (`rtlbt_parse_firmware_v2`: sections 0x01
  snippets, 0x03 security header only when key_id != 0, 0x02 dummy; subsections ordered by eco/opcode) -> fragments -> read local
  version again. Firmware from linux-firmware (`rtl_bt/rtl8852bu_fw.bin`, Realtek redistributable licence, pin like the Intel `ibt-*` files in
  `tools/bt/fetchfw.sh`). Driver glue next to `kernel/drv/bt/btintel_drv.fi`; USB model in `tools/usbredir/` for QEMU.

## Card reader Genesys GL9750 17a0:9750 (not started)
- SDHCI PCI class 08:05; Linux `sdhci-pci-gli.c` quirks (GL9750: 1.8 V signalling and `gli_set_9750`, tuning, `SDHCI_QUIRK_*`). QEMU `sdhci-pci` for the base driver.

## iGPU 1002:15e7 energy (probe modules done, never run on the device)
- No driver: the GOP framebuffer is all there is, the SMU/GFX state is whatever the firmware left. Suspected cause of the ~25 W that the package RAPL does not see (unproven).
- Sources and the safe SMU messages: `docs/gpu/AMD-RENOIR-POWER.md`. Packages `amdpci`, `amdprobe` (read-only) and `amdpwr-*` (one write action each): `tools/amdprobe/README.md`, gate `amdprobe` (fake SMU on the host).
- Needed on the device: run the read-only probes; `amdpwr-gfxlow` only if GFXCLK idles at its maximum; compare `/proc/battery rate` before and after.
