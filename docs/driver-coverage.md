# Driver coverage — standard device classes (audit 06.12.2026, main ab71fac94)

Goal (Boss, 06.12.2026): Osum ships the standard driver classes Windows and Linux always ship. This file is the audit: class x driver x status x QEMU gate x real hardware.

Legend
- Status: `done` = built in and used, `partial` = exists but opt-in / incomplete, `protocol` = only the host-testable protocol half, `store` = loadable package (Treiber-Store), `missing` = nothing in the tree.
- QEMU gate = a gate under `tools/` proves it in QEMU or on the host. Real HW = seen on a real device (`/proc/drivers` read 06.12. from HP-ORIENTOS and LIVE-6188-4 Surface Laptop Go), `unverified` = no real-device proof.
- Reference IDs are from the public Linux drivers (class driver and ID tables), listed so a worker can match them; they were NOT checked against the tree unless marked `in tree`.

Real-device facts read on 06.12.2026 (`/bin/cat /proc/drivers`, `/proc/gpu`, `/proc/intelgpu`)
- HP-ORIENTOS (Kaby Lake-U, 103c:827d): intel-gpu `seen` (8086:5916) but `/proc/intelgpu = off`, `/proc/gpu = fb`, `hw_cursor 0`. Realtek PCIe card reader 10ec:522a (`unclaimed`, class 0xff00). Three USB UVC cameras: 05c8:080b, 05c8:0396 (class 0x0e, `drv=none`), Validity fingerprint 138a:0092 (class 0xff, none), Intel BT 8087:0a2b (class 0xe0, none). 15 PCI devices unclaimed (LPSS I2C/UART 9d60-62, CSME 9d3a, SMBus 9d23, PMC 9d21, Gaussian 1903, ISH 9d35...), 48 ACPI IDs without driver (touch WCOM481A, HPQ sensors INT3403 thermal, INT343D...).
- Surface Laptop Go (Tiger Lake-U): intel-gpu `seen` (8086:9a49) but ids table `lib/gpu/intel/ids.fi` only knows Gen9 SKL/KBL, so the native driver cannot bind it (`/proc/intelgpu = off`, `/proc/gpu = fb`). Camera hub 045e:0990 x5 (class 0x0e, `drv=none` x4, one interface shows `usb-drv7` = RNDIS binding: not a class match: the found list (MAX_FUND 10) overflowed because the unbound camera re-enumerated on port 6 every rescan, and the last slot kept the driver of an earlier device; fixed in `usbbind.found_new`, gate `usbfund`), Intel BT 8087:0026 (class 0xe0, none). Unclaimed: THC/IPTS 00:10.6 a0d0 (class 0x0901), SRAM/Gaussian 0a.0, SMBus 14.2, CSME 16.0, LPC, PCIe bridge 06.0, WLAN AX201 14.3 shows `iwl seen` (store `bound=0 failed=1`, other worker).

## Coverage table
- Surface LIVE-e461 (Tiger Lake-U 8086:9a49, SAM keyboard/touchpad 045e:09ae/09af, read 09.12.2026 on build a169f736 universal): working = WLAN AX201, BT AX201, SAM keyboard+touchpad (`/proc/inputdiag` badcrc=0), battery over SAM (`/proc/battery` valid=1 source=sam), backlight via PWM, HDA codec Realtek 10ec:0274 (speaker pin 27, no underruns; sound itself not heard yet), fb display. Not working / not exercised: camera 045e:0990 unbound, touchscreen THC a0d0 (no driver), NVMe 1e0f:0001 only on demand (`nvme` word, not touched on the live stick), `/proc/hwid` empty (`smbios_ok=0`: `hwid.find` only scans 0xF0000, a UEFI-only machine has SMBIOS only in the EFI configuration table; the loader passes the RSDP but not SMBIOS), s2idle LPS0 `_DSM` not resolved (`lps0=0`).

| Class | Driver / path in tree | Status | QEMU gate | Real HW | Notes / missing |
|---|---|---|---|---|---|
| NVMe | `kernel/drv/blk/nvme.fi` | done | `classes`, `usbfull` boot | Surface (seen, root disk 1e0f:0001) | no APST/power states known |
| SATA AHCI | `kernel/drv/blk/ahci*.fi` | done | `ahci` (pre-red) | HP (seen, 8086:9d03) | RAID row `ahci-raid` matches only, no VMD/RST |
| IDE/PIIX | `ide` row | partial | boot | no | legacy only |
| virtio-blk | row `virtio-blk` | done | `classes` | n/a | |
| SD/MMC (SDHCI 0x0805) | none | missing | none | HP card reader is Realtek (below) | r1254 |
| Realtek card reader (rtsx PCIe) | none | missing | none | HP 10ec:522a unclaimed | ref IDs: 10ec:5227, 5228, 5229, 522a, 5249, 524a, 525a, 5260, 5261, 5286, 5287 (rtsx_pci); USB 0bda:0129, 0138, 0140, 0177, 0307 (rtsx_usb) |
| xHCI | `kernel/drv/usb/xhci.fi` (2399 lines) | done | `xhci`, `usbfull`, `usbhid` | HP: only Thunderbolt xHCI ran (r98); Surface 2 xHCI seen, keyboard/mouse detected | isochronous in xhci since r813 |
| EHCI / OHCI | `ehci.fi`, `ohci.fi` | done (legacy) | `usbfull` | n/a | no UHCI (class 0c03.00) row, USB1 companion controllers missing |
| USB hub | usb-hub (DRV_HUB) | done | `usbmulti` | Surface (usb-drv5 bound) | |
| USB HID kbd/mouse/generic | usb-hid (DRV_KBD/MOUSE/HIDGEN) | done | `usbhid` | Surface (usb-drv2 bound) | gamepad/joystick class: parser exists (`hidrep`), no gamepad mapping/API |
| USB mass storage | usb-msc, `kernel/usb/mscwire.fi` | done | `usbfull`, `usbmscperf`, `usbexfat` | Surface (usb-drv3 bound) | UASP missing |
| USB audio (UAC1/UAC2) | only isoc OUT test bed `isoctest` (DRV_ISOTEST) | partial (test bed) | `xhciisoq` 12/0 (QEMU `usb-audio`) | none | no descriptor parser (`lib/uac` added in this audit), no audio-hub backend, no volume/rate control, no capture; r1253 |
| USB video (UVC 0x0e) | `kernel/drv/video/uvc`, `kernel/usb/usb/usbuvc.fi`, `lib/uvc/uvc.fi` | QEMU-only (one frame at bind) | `uvcqemu` 18/0 (usbredir camera gadget), `uvc` host | HP 3 devices; Surface 045e:0990 `driver=none`, no /dev/video on build a169f736 (before the r1355 full-descriptor re-read), retest on the 09.12. image | no /dev/video, no streaming, no MJPEG decode; r1252 |
| USB serial (cdc-acm 0x02/02, FTDI 0403:6001/6010/6014, CP210x 10c4:ea60, CH341 1a86:7523, PL2303 067b:2303) | none | missing | none | n/a | developer cables; add as roadmap |
| USB printer / scanner | none | missing | none | n/a | out of scope until print stack exists |
| USB Ethernet | `kernel/drv/net/usbnet` ECM, NCM, RNDIS, AX88772, AX88179, RTL8153, CH336/397 | done | `usbnet`, `usbecm`, `usbrndis`, `usbeth` | Surface (usb-net bound) | r8152 variants beyond RTL8153 untested; camera `usb-drv7` row was a stale found-list slot, not an RNDIS bind (gate `usbfund`) |
| PCI Ethernet | e1000 (8254x + ICH/I217/I219), r8169 (8139, 8169, 8168, 8161, 8167, 8136, 8125, 8126), virtio-net, pcnet | done | `nettest`, `netcheck`, `classes` | HP/Surface have no wired NIC | missing: Intel I210/I211 (igb 8086:1533, 1539, 157b), I225/I226 (igc 8086:15f2, 15f3, 125b), 82599/X540/X550 (ixgbe), Broadcom tg3 14e4:1659, RTL8125 ok, Atheros/Qualcomm alx 1969:10a1, e1000e 82574 8086:10d3, Aquantia 1d6a:* |
| WLAN Intel | built-in `kernel/drv/net/wlan/iwl` (8265 HP bound) + store `lkpi-iwlwifi` (AX200/201/210/211) | done / store | `wlan*`, `lkpiax201` (ax201.sh) 49/0 | HP 8265 bound; Surface AX201 bound + online (09.12., build a169f736: `auto=up`, drop=0, rekey ok, reconnects itself after a reboot from `/esp/wlan.cnf`) | |
| WLAN Realtek (rtw88/rtw89) | store `rtw89` package build (`compat/linuxkpi/rtwpkg.sh`, rtw8852b fw) | store (QEMU fake only) | `compat/linuxkpi` host harness | none | ref IDs rtw89: 10ec:8852, b852, 885b, 8851, 8922; rtw88: 10ec:b822, c822, c82f, 8822 (USB 0bda:*). No rtw88, no USB WLAN (rtl8821cu, mt7921u) |
| WLAN MediaTek / Qualcomm / Atheros | none (ar9271 USB only in `lib/wlan`) | missing | none | n/a | ref IDs mt7921 14c3:7961, 0608; ath10k 168c:003e; ath11k 17cb:1103; ath9k_htc 0cf3:9271 in tree |
| Bluetooth USB | usb-bt (DRV_BT), `kernel/drv/bt/btusb.fi`, `lib/bt` | partial (other worker: Intel fw loader) | `bt` (tools/bt/qemu.sh) | HP 8087:0a2b; Surface 8087:0026 bound (09.12.: `intel ok`, ibt-19-0-4.sfi, state ready) | Realtek/MediaTek BT need fw loaders (rtl8761 0bda:8771, mt7921 0489:e0cd) |
| HD Audio | `kernel/drv/snd/hda` + `hdmi.fi` | done | `audio` | HP, Surface (seen) | HDMI audio only via hdmi.scan; no jack detection UI proof |
| AC97 | `kernel/drv/snd/ac97` | done | `audio` | n/a | |
| Mic / capture | `mic.fi`, `captest.fi` | partial | `audio` | unverified | |
| Intel GPU native | `kernel/drv/gpu/intel`, `lib/gpu/intel` | partial: Gen9 + Gen11/12 display flip (host+QEMU only), opt-in `intelgpu`/`intelgpuback`, `intelgpuoff` forces fb, default policy list empty until real proof | `intelgpu` host, `intelgpukernel` | HP: off (GPU `fb`), Surface: off, new code not yet run on either | default-on per id after a real run (`nativepolicy.fi`); no hardware cursor in `/proc/gpu` (`hw_cursor 0`), vblank counter only, no vsync IRQ, no Gen12 engines/AUX |
| virtio-gpu / VMSVGA / bochs | `kernel/drv/gpu/vgpu`, `vmsvga`, `gfx/vmode.fi` | done | `vgpu*`, `display` | n/a (VM) | |
| UEFI GOP framebuffer | `fb` | done | all | HP, Surface | the only real-HW display path today |
| AMD GPU | none | missing | none | n/a | amdgpu via linuxkpi (large); r1255 |
| NVIDIA | none | missing | none | n/a | basic modeset/GOP only; r1255 |
| PS/2 | `ps2`, `ps2m`, `kbd` | done | `ps2*` | HP (ps2 seen) | |
| I2C-HID / LPSS I2C | `lpss-i2c`, `i2c-hid` | done (Surface fix: pciassign) | `i2camd`, `hwprofile` | Surface (09.12.): 3 LPSS controllers up, no I2C-HID device in AML (keyboard/touchpad go over SAM), blind address list leaves ctrl 00:15.0 `hung` (harmless) | touchpad parser work by other worker |
| Touchscreen / pen (THC, IPTS, WCOM481A, ELAN, Goodix) | `module/store/intelthc.fi` + `lib/thc` (signed store package `intelthc`, polling) | partial: pen + finger decode written, both untested on the device | `thc` (host oracle + 32 mutants, QEMU sim bind, pen + two-finger sequence through `/proc/touchev`), `ipts` (heatmap/contact oracle + 38 mutants) | Surface 00:10.6 a0d0: v1/v2 stayed silent (12.12.: driver listened on RX channel 0, the IC answers on channel 1; fixed in v3, device result in the section below). Pen (MPP 1.0/1.51 samples) is decoded; fingers come from the multi-touch heatmap through `lib/ipts` (contact detection, tracking, palm) into `k_input_touch`; the heatmap frame layout is read from iptsd, not measured. HP ACPI WCOM481A: i2chid binds it through `_DSM` (fixed 8.12., not yet seen on the device) | r1257 |
| Sensors (ALS, accel/gyro, hinge, ISH 8086:9d35 / a0fc) | none | missing | none | HP ISH 00:13.0 unclaimed | |
| Fingerprint (Validity 138a:0092, Goodix 27c6:*, Synaptics 06cb:*) | none | missing | none | HP 138a:0092 class 0xff unclaimed | libfprint-style protocol, vendor firmware; r1257 |
| Gamepad | HID generic only | partial | `usbhid` | unverified | |
| Thermal / fan / power (ACPI EC, battery, AC, lid) | `acpi-ec`, `-battery`, `-ac`, `-lid` | done | `acpi*`, `powermon` | HP, Surface | INT3403 thermal / INT340E DPTF, ACPI0003 ok; no thermal zone driver |
| Watchdog | `kernel/drv/wdt` (TCO) | done | `wdt` | Dell proved | |
| SMBus (8086:9d23 / a0a3), GPIO INT34C5, SPI (9d24 / a0a4), CSME/MEI (9d3a / a0e0), PMC SRAM (9d21), Gaussian (1903) | none | missing | none | HP + Surface unclaimed | r1258: bind or deliberately ignore |
| PCIe bridges / hotplug | `pcie.fi`, `ecam*.fi`, `pciassign.fi` | partial | `pci*` | unclaimed bridges listed | |
| Thunderbolt / USB4 | only the xHCI function | partial | none | HP TB xHCI ran | no tunnelling |
| TPM | `lib/tpm` | partial | `tpm` | unverified | |

## Intel THC (Surface Laptop 4 touchscreen/pen): what to check on the device

Install the package (`drvfeed install intelthc` or the feed bundle from `tools/thc/build.sh`), reboot, then:

Every module line goes through `thcmod/say.fi` (one `k_puts` per line): `k_dec`/`k_hex` reach only the serial port, so v1/v2 logged `bringup rc=` without the number. Live registers: `/bin/regdump 00:10.6 0 1200 12` (data ring = channel 1: control `0x29`, head moves with every frame; channel 0 block at `0x1100` stays zero); `/bin/regdump 00:10.6 0 12a0 8` are the channel-1 counters.

1. `cat /proc/drivers`: line for `8086:a0d0` must show `drv=intelthc src=store bind=bound`. `bind=failed rc=` means module_init returned that code (2 wrong id, 3 no BAR0, 4 bring-up/rings failed, 5 poll hook denied).
2. Boot log: `intelthc: bringup rc=0` (any other value is the stage in `lib/thc/thcinit.fi`: 1 quiesce, 2 ready, 3 quiesce release, 4 reset, 5 rx ready, 6 config marker `$TIC` missing, 7 SPI command, 8 ring head not zero, 9 rx enable, 10 tx send), then `intelthc: touch id=<n> mode=<n>`. `touch id=4096` means the descriptor has no IPTS touch report (non-Microsoft touch IC): the driver stays silent on purpose.
3. Hover and touch the pen on the screen, `cat /proc/inputdiag`: `pen` counters must rise. Check that the pointer follows the pen in the 9600x7200 coordinate space (rotation/orientation of the panel is not handled).
4. Fingers (`/var/log/klog` lines of the module, in this order): `intelthc: first rx code=5 size=<n>` (the descriptor answer: RX works), `intelthc: desc bytes=<n> touchids=<k>` + `desc+<offset>` hex lines (copy them into the report if `touch id=4096`), `intelthc: first input id=<n> size=<n> head=...` (first touch data report), then a `intelthc: stats polls=... head=... rx=<frames> bytes=<n> input/feat/desc/o=<a>/<b>/<c>/<d> bad=<n> tx=<ok>/<fail> hm=<heatmaps> rej=<rejected> fng=<finger records> rf=<refused> np=<unparsed> id<id>=<count>/<bytes>...` line 10 s after load, then every 30 s while the numbers change. Reading it: `rx=0` and `head=0x80` after 10 s = the THC delivers nothing (bring-up/mode-set problem: look at `tx=` and `tx failed <rc>` lines); `rx>0` but `input=0` = only descriptor/feature frames; `input>0, hm=0, np>0` = the layout differs from iptsd (the `unparsed` lines carry the first 32 bytes); `hm>0, fng=0` = heatmaps arrive but no contact was found (thresholds); `fng>0` = fingers reach the input stack: `cat /proc/touchev` (drains the ring) must show `DOWN/MOVE/UP` records with device 1.
5. Watch for `Blocked an interrupt request due to source-id verification failure` in the kernel log: the driver polls and does not use the THC interrupt, so it must not appear from this driver.
6. LTR (`50 us` active, `100 ms` idle) and SPI speed/mode come from ithc-linux defaults and the IC's own config; truncated frames show as `rc=` in the sim line only, on the device check for repeated `intelthc: rx rc=` errors and `intelthc: thc flags err=...` lines (controller error flags, logged for the first four events).
7. Periodic `intelthc: regs ...` lines (controller control/irq/error/spi words, then per channel status/head/tail/control/counters) are logged with every stats block: a silent panel shows there whether the IC delivered anything (`rx1 cnt` moves) and whether the ring head advanced.

## Linux reference ID lists per class (to extend drvreg / usb binding)

- USB class codes: 0x01 audio (sub 1 control, 2 streaming, 3 MIDI), 0x03 HID, 0x07 printer, 0x08 mass storage, 0x09 hub, 0x0a CDC data, 0x0e video (sub 1 control, 2 streaming), 0xe0/01/01 Bluetooth, 0xe0/01/03 RNDIS, 0xef/02/01 IAD composite (needs interface-level binding), 0xff vendor.
- PCI class codes: 0x0106 AHCI, 0x0108 NVMe, 0x0200 Ethernet, 0x0280 WLAN, 0x0300 VGA, 0x0403 HDA, 0x0805 SD host (SDHCI), 0x0c03 USB (prog-if 00 UHCI, 10 OHCI, 20 EHCI, 30 xHCI), 0x0c05 SMBus, 0x0901 Intel THC/touch, 0x1180 signal processing (thermal/Gaussian), 0x0780 CSME/MEI.
- Intel NICs (e1000e/igb/igc): see table; Realtek 10ec:8168/8125 in tree.
- UVC: bInterfaceClass 0x0e; Linux uvcvideo additionally quirk-matches (046d:0825, 0c45:6340, 04f2:b2ea...). Payload header bit FID/EOF/ERR in tree (`lib/uvc`).
- UAC: bInterfaceClass 0x01 + AS format type I PCM (UAC1 bcdADC 0x0100, UAC2 0x0200 clock source), feature unit mute/volume (SET_CUR 0x01), sampling frequency endpoint control 0x0100.
- SDHCI: PCI class 0x080501 (prog-if 01), vendors 8086 (various), 1217:8120 O2Micro, 197b JMicron 2381, 1180:e823 Ricoh, 15b7 SanDisk.
- Intel display ids by generation: Gen9 SKL 1912/191b/1916, KBL 5916/591b/5917/87c0, Gen11 ICL 8a52/8a5a, Gen12 TGL 9a49/9a40/9a60/9a68/9a78, ADL 4680/46a6/46a8.

## Gaps registered in the roadmap (group Treiber-Standardklassen)

Existing, not duplicated: r1252 UVC, r1253 USB audio + HDMI audio, r1254 SD/rtsx, r1255 AMD/NVIDIA, r1256 WLAN/BT vendor classes, r1257 touch/sensors/fingerprint/gamepad, r1258 chipset leftovers. New in this audit: Intel GPU default-on for supported IDs with fallback and Gen11/12 ids, USB serial class, wired NIC vendor set (igb/igc/ixgbe/tg3), 045e:0990 RNDIS misbinding, UHCI/USB1 support.

## What this audit changed in the tree

- `lib/uac/uac.fi`: UAC1 descriptor parser (protocol half, like `lib/uvc`), gate `tools/uac/run.sh`.
- Not implemented (honest): audio-hub USB backend, UVC driver, SD host, GPU default switch. None could be proven on a real device in this session.
