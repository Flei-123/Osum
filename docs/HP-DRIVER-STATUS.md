# HP-ORIENTOS (103c:827d) driver status and what to check on the device

Audit of 9.12.2026 against main a169f736a. Everything here was derived from the source tree and the host/QEMU
gates; nothing was run on the HP itself. "Check at the HP" lists the one command or action that settles it.

## 1. WLAN reconnect after reboot

Retry machine (`lib/wlan/autojoin.fi`, driven by `kernel/net/wlan_auto.fi` `task_step`) was read end to end:

- Every failure of `auto_attempt` ends in `fail()` -> `backoff()` (2, 4 ... 64 s), never in a terminal state.
  `AS_NO_CONF` (config not yet readable), `J_NO_NET` (SSID missing from the directed scan), auth/assoc/M1/M3
  timeouts and DHCP failure all retry forever. The directed scan carries the SSID as hint, so a network that is
  not in the 16-entry broadcast table is still found.
- A failed attempt leaves the access point before the next one starts (`lib/wlan/iwl_peer.fi`, `iwl_session.fi`, since
  29.12.2026). Before that the next scan crashed the firmware, every reload of the card took 4.7 MiB for good, and after
  some hours without an access point the adapter was gone until the next boot. Gate `wlan-rejoin`.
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

Linux comparison (current `sound/hda/codecs/conexant.c`): there is NO row for 103c:827d. The `cxt5066_fixups` HP rows
are dock (`HP_DOCK`), mute-LED GPIO, `HP_GATE_MIC`, `HP_MIC_NO_PRESENCE` and Spectre/ZBook/EliteOne models; none is
this subsystem. For 14f1:2008 (CX8200) Linux only does generic work: EAPD 0x02 on every EAPD pin (two EAPD pins on
this codec -> not "dynamic"), `pin_amp_workaround`, sync_write after resume, and the generic auto-parser with headphone
auto-mute. EAPD was already ours (`enable_all_eapd`), so `lib/hdaquirk/quirktab.fi` gets no row on purpose; the oracle
pins this ("CX8200 on the HP 827d: no quirk ops").

Headphone auto-mute (new, r1359): `kernel/drv/snd/hda/hdacore/hda_jack.fi` + pure policy `lib/hdaquirk/automute.fi`.
After the output path is set up the headphone pin (default config device 2, pin 22 here, pincap bit 2 presence
detect) is routed to the stream's converter (`hda_path.setup_hp_jack`, `hda_ctrl.seek_dac_to`). `hda_jack.poll` runs
on the audio tick every 250 ms, reads pin sense (verb F09, bit 31) and sets pin control: headphone pin 0xC0 always,
speaker pin 23 -> 0 while a plug is in, back to 0x40 when it is pulled. Polled, not unsolicited: the shared unsolicited
queue is drained by `hdmi.fi`, which drops foreign tags (follow-up: dispatch by tag). If pin 22 cannot reach the same
converter (`jackroute 0`) the speaker is NOT muted (silence would be worse); only the sense is reported.
`/proc/audio` new lines: `jackpin` (nid, 0 = none), `jackroute` (1 = muting active), `jackplug` (1 = plug seen),
`jackchgs` (number of plug/unplug changes seen).

Test tone: `noise` is the crash test (`krach`), NOT a tone, never use it for audio. Working ways:
1. Boot words `audio audsine` (440 Hz sine, 1 s at boot; add `audlong` for 5 s, `audgraph` prints the routing graph to
   serial) in the kernel command line of the HP boot entry, like the other boot words. Speaker first; then repeat with
   headphones plugged in before power-on and watch `jackplug` in `cat /proc/audio` afterwards.
2. In the running system `play <file.wav>` (16 bit WAV or MP3; `play -i <file>` only prints info); a 48 kHz sine WAV
   is made on the host by `bash tools/hda/mkmedia.sh <dir>` (-> `ton.wav`).

What the Boss checks at the HP: (a) `cat /proc/audio`: `jackpin 22`, `jackroute 1` (if 0 the pin 22 path does not reach
dac 16: send the output), `jackplug 0` without plug; (b) 440 Hz tone from the speaker; (c) plug headphones, wait 1 s,
`cat /proc/audio` shows `jackplug 1`, `jackchgs` +1, the speaker goes silent and the tone is in the headphones;
(d) unplug: speaker back. If the speaker stays silent although `underruns 0`, `starts` > 0: send the pin lines and
`/proc/audio` fully (candidate: EAPD/GPIO power of the speaker amp, which Linux does not touch for this model either).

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
