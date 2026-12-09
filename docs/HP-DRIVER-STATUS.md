# HP-ORIENTOS (103c:827d) driver status and what to check on the device

Audit of 9.12.2026 against main a169f736a. Everything here was derived from the source tree and the host/QEMU
gates; nothing was run on the HP itself. "Check at the HP" lists the one command or action that settles it.

## 1. WLAN reconnect after reboot

Retry machine (`lib/wlan/autojoin.fi`, driven by `kernel/net/wlan_auto.fi` `task_step`) was read end to end:

- Every failure of `auto_attempt` ends in `fail()` -> `backoff()` (2, 4 ... 64 s), never in a terminal state.
  `AS_NO_CONF` (config not yet readable), `J_NO_NET` (SSID missing from the directed scan), auth/assoc/M1/M3
  timeouts and DHCP failure all retry forever. The directed scan carries the SSID as hint, so a network that is
  not in the 16-entry broadcast table is still found.
- `ops_setup` / `ops_peer_add` are idempotent for a repeated attempt on the same `Mvm` (`ctx_ready`, `peer_added`).
- Firmware death goes to `wlan_recover` (retry with backoff), not to a dead state.
- `/etc/wlan.conf` is read through the VFS on every attempt, so a late root mount only delays the first join.

No terminal state was found in the code, so a permanent "never reconnects" is not explained by the join path.
Candidates that cannot be settled offline: (a) the join works but the uplink view is `V_NONE`
(`kernel/net/netnoview.fi`, shown as "not connected"), (b) the config was not flushed to the SSD before the
previous shutdown. Check at the HP, in the failing state, before touching Wi-Fi:

    cat /proc/wlan      # auto=<state> rc=<n> tries=<n>, ip= line, nstate= noview= noviewby=
    cat /etc/wlan.conf  # empty or missing = config lost, not a join problem

`auto=retry rc=-102` = SSID not heard, `rc=-111/-105..-108` = handshake failures, `auto=no-conf` = config missing,
`auto=up` with `noview` = Split-Brain (r1352).

## 2. Bluetooth settings widget IDs

Fixed on main before this audit (98739272f, ff3409b99): `setbt.fi` has no literals any more, all IDs come from
`settings/setids.fi` (`K_BT_*`, 1600..1699). The old values 153..155 collided with `K_TP_EDGE/LOCK/EXT`, and
`setclick.fi` routes the touchpad range before `setbt.owns`. Gate `tools/setids/run.sh` 6/0; counter-proof:
the old `setbt.fi` (literals 153..155) is rejected by the stray-const rule and by the collision check on ID 154.

## 3. Touch over GpioInt instead of 8 ms polling

Not done. Needs the Intel LPSS GPIO (INT344B) community/pad register model, the `_CRS` GpioInt pin
(TPL0 pin 72, CPD0 pin 82) and an IRQ route into `i2chid`. There is only `kernel/drv/hid/amdgpio.fi`, and QEMU
has no Intel pinctrl model, so only a simulated gate (like `tools/touchsim`) would be possible, which proves
nothing about the pad configuration. Polling works today (touchscreen binds, touchpad runs).

## 4. Audio (Conexant 14f1:2008, subsystem 103c:827d)

No quirk row was added on purpose: there is no Conexant code or pin dump from the HP in the tree, and Linux
`patch_conexant.c` has no fixup for subsystem 103c:827d (its HP rows are mute-LED/GPIO and Spectre-specific).
The generic path takes pins from the codec default configuration (verb F1C) and `hda_ctrl.eapd_set` already
handles EAPD. Missing for real: pin-sense (verb F09) headphone/speaker switching. Test tone exists
(`noise`, `play`, `vplay`). Check at the HP: `cat /proc/audio` (subsys, pin lines), then `noise`.
If it is silent, send the `/proc/audio` pin lines; a quirk row goes into `lib/hdaquirk/quirktab.fi` with that data.

## 5. Fn keys

Covered by existing code and gates: ACPI Notify 0x85/0x86/0x87/0x88 in `kernel/pwr/hotkeys.fi`
(`notify_action`), backlight chain `kernel/pwr/blchain/`, gates `fnkeys`, `blchain`, `acpibl`.
Check at the HP: press the brightness keys, then `cat /proc/hotkeys` (counters) and the backlight pwm write
counter (was 0 on the last run).

## 6. Standby S3

Gates exist (`s3`, `s3dev`, `s3rtc`, `s3acpi`, `s3smp`, `s3ovmf`). Not re-verified here. At the HP: one
standby cycle, then `/proc/s3` and `dmesg`-equivalent lines for AHCI, xHCI, HDA, I2C-HID and Wi-Fi resume.

## 7. SD card reader Realtek 10ec:522a, fingerprint 138a:0092

- rtsx (RTS522A, PCIe class ff00) is not an SDHCI controller. Linux `rtsx_pci` talks through a host command
  buffer and ring (HCBAR/HDBAR), needs the card power/clock/pull-up sequence per chip, and the SD/MMC protocol on
  top. QEMU has no rtsx model, so a driver could not be tested anywhere except on the HP. Decision: not started;
  a blind driver would add an unverified DMA engine to a machine that is the only test target.
  Next step when wanted: dump BAR0 registers and the chip revision from the HP (`/proc/pci`), then build the
  command-buffer layer against a simulated device first (same pattern as `tools/i2csim`).
- Fingerprint 138a:0092 (Validity/Synaptics, USB): proprietary, firmware-uploaded protocol with a TLS-like
  session; no standard HID class. No driver needed or planned.
