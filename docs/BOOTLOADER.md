# osboot — own boot loader (default since 04.11.2026, Limine = fallback)

## Limine (fallback)
- ESP root: `osum.mb`, `root.img`, `limine.conf` (+ `/boot/limine.conf`), `/EFI/BOOT/BOOTX64.EFI` (Limine), `limine-bios.sys`; BIOS stage via `limine bios-install` (tools/usbimg/build.sh).
- Protocol: multiboot1. `osum.mb` is ELF32 (i386), LOAD at 0x100000 (text) and 0x800000 (data+bss, ~17.5 MiB), entry 0x100030, header flags 7 (aligned modules, memory info, video mode 32 bpp).
- The kernel reads from the multiboot info: flags, cmdline (bit 2, boot words like `nmihard=`), modules (bit 3, `root.img`), memory map (bit 6), framebuffer (bit 12, offsets 88..115). RSDP: EBDA/0xE0000 scan, under UEFI scan of map types 3/4 (kernel/acpi/acpi.fi).
- OTA A/B: kernel/lib/ab.fi rewrites one byte `default_entry: N` in `/limine.conf` on the ESP (confirm/rollback).

## osboot (UEFI, x86_64)
- Sources: `boot/uefi/*.fi` (Firn, `--profile=kernel -c`), `boot/uefi/entry.s` (MS-ABI entry, `efi_call` thunk, handoff trampoline).
- Build: `tools/bootloader/build.sh <out>/BOOTX64.EFI` — firnc ELF object + `ld -m i386pep --subsystem 10` -> PE32+. Code is RIP-relative, no relocations needed.
- Modules: `efi` (table offsets, allocation), `con` (text out, keys), `fsys` (SimpleFileSystem of the boot volume), `cfg` (config), `menu` (entries, timeout, digits/arrows/Enter), `elf32` (multiboot ELF32 + header check), `mbinfo` (multiboot1 info, modules, RSDP copy, memory map, ExitBootServices), `video` (GOP init + multiboot framebuffer tags), `splash` (logo, spinner, key window), `limine_cfg` (limine.conf reader), `tramp` (copy list, own identity page tables).
- Config `/osboot.cfg` (generate from limine.conf: `tools/bootloader/mkcfg.py limine.conf osboot.cfg [--timeout N] [--resolution WxH]`):
  ```
  timeout 5
  default 1
  resolution 1280x800
  entry OrientOS
  kernel /osum.mb
  module /root.img
  cmdline modfs osum ...
  ```
  `default` larger than the entry count falls back to 1 (slot B missing -> slot A). `timeout -1` = wait for ever, a missing timeout = 5 s.
- Handoff: segments are copied into place AFTER ExitBootServices by a trampoline in a low LoaderCode page (own 4 GiB identity map, own GDT, own stack), then long mode -> compat -> paging off -> EFER.LME off -> `jmp entry` with eax=0x2BADB002, ebx=mbi. Reason: under OVMF 0x800000 is ACPI NVS, so the kernel range cannot be allocated before exit (Limine overwrites it too).
- RSDP: taken from the EFI configuration table and copied into an ACPI-reclaim page below 1 GiB, so the unchanged kernel finds it in the map.
- Low allocations (mbi, module table, modules, map) are placed from 64 MiB upward (the product kernel sits at 22 MiB and ends near 46 MiB) (the kernel only maps the first GiB and uses windows near 1 GiB, e.g. fb `win=0x3e400000`).
- Errors (missing config / no usable entry, missing kernel/module, not ELF32, no multiboot header, kernel range not RAM, ExitBootServices failed) are printed. With a single entry the loader returns to the firmware after 5 s; with several entries it opens the menu with a 5 s countdown on the next untried entry (slot fallback) and only returns to the firmware when every entry failed.

## Damaged or missing config (18.12.2026)
- Cause of the night the Surface sat in the menu: a menu countdown stopped at ANY key event (a stray key from the type cover) and then waited for ever; nothing in the config was needed for that.
- `timeout N` (seconds, max 3600): without the line or with an unreadable value the default 5 s applies. Only `timeout -1` waits for ever. `timeout 0` boots at once (BIOS used to wait for ever on 0).
- A menu opened by Esc/F8/Shift, or moved with an arrow key that changes the selection, counts down `max(timeout, 30)` s. Other keys are ignored; Enter and digits still choose.
- Lines the loader cannot read are skipped and counted (`osboot: warning: N unreadable config line(s), first at line L`); entries without a kernel line are dropped; `default` that is missing, not a number or beyond the entry count is 1. UEFI and BIOS share `boot/common/cfg.fi`.
- No usable entry in `/osboot.cfg` (empty, cut off): the loader reads `/osboot.bak` (`osboot: warning: osboot.cfg has no boot entry, using osboot.bak`). OTA (`oaesp.su_cfg_commit`) moves the old config to `osboot.bak` before the new one is renamed in place; `tools/qa/hw_walk/trial_esp.py` copies it first and installs the new config via `osboot.nw` + hash compare + `mv`, and keeps the old config (and does not reboot) on any failure.
- Gate: `tools/bootloader/cfgsafe.sh` (OVMF), plus the unreadable-line cases in `run.sh`/`bios.sh`.

## Default boot: no menu, logo + spinner (r2309)
- Config keys (all optional): `menu hidden|shown` (default hidden), `keywait <ms>` (key window, default 300, also the minimum logo time), `logo <path>` (default `/osboot.logo`).
- Hidden menu: the screen is filled black, the logo is area-averaged (fractional box filter on premultiplied RGBA) to a height of `176 * screen_height / 1080` px and drawn centered, eight antialiased dots (4x4 supersampling, sized by the same factor) rotate below it (80 ms timer event, advanced between 1 MiB read chunks, every 512 KiB of gunzip output and during the key window). After ExitBootServices the loader cannot animate any more; the kernel continues the same spinner (see "One continuous spinner" below). Text output is hidden (attribute black on black) but still goes to the serial console; errors and the menu reveal it again.
- Menu only on Esc, F8 (SimpleTextInputEx scan codes 0x17/0x12), or any keystroke that reports Shift in `KeyShiftState`, read during the key window (keys pressed before the loader started are still buffered); or after a failed entry. `menu shown` keeps the old behaviour (timeout from the config).
- Logo file `/osboot.logo` (`tools/bootloader/mklogo.py <png> <out> [--height 384]`): magic `OBL2` (`OBL1` still accepted), u32 width, u32 height (little endian), then width*height straight RGBA bytes. mklogo turns the brand signet (`assets/brand/signet-1024.png`, 1024 px) into the white disc with the compass (ring blackened, hole filled, cropped to the disc) at 384 px; the loader scales it to the screen, so the picture is sharp at any GOP mode. The product name is not part of the loader.
- GOP mode: `resolution WxH` in the config wins. Without it the loader reads the panel's native size (EDID active/discovered protocol, first detailed timing) and switches to that mode if the firmware lists it; without EDID the firmware's current mode stays (like Limine). `osboot: gop WxH, modes: N` goes to the serial console.
- Timing: the TSC is calibrated against `Stall`; `osboot: read N MiB in M ms, loader total T ms` and `osboot: frames F` (spinner steps) are printed before the kernel starts, and the kernel command line gets ` osbl=<read ms>,<total ms>` (readable on a real device).
- Entries: `/osboot.cfg` only (`entry`/`kernel`/`module`/`cmdline` plus `default N`); there is no `limine.conf` fallback. `kernel/lib/ab.fi` and OTA flip/arm slots by rewriting `default N` in `osboot.cfg`; an old `limine.conf` on an installed ESP is converted once (`kernel/user/bootmigrate.fi`).
- Default: `bash tools/usbimg/build.sh <out>` puts osboot at `/EFI/BOOT/BOOTX64.EFI`, writes `/osboot.cfg` (with the boot entries) + `/osboot.logo` to the ESP and `/boot/{BOOTX64.EFI,osboot.cfg,osboot.logo,osboot-stage0.bin,osboot-stage2.bin}` into the root. There is no `/EFI/limine` fallback loader.
- Installer (`kernel/user/installer.fi`, `install.fi`): copies `/boot/BOOTX64.EFI` to `/EFI/BOOT/`, writes `osboot.cfg` (converted from the image menu) and `osboot.logo` to the ESP root.
- OTA (`kernel/user/ota/otaloader.fi`): the overlay ships `/usr/share/osboot/{osboot.efi,osboot.cfg,osboot.logo}` (`tools/ota/overlay-extras.txt`). An installed osboot is never overwritten with an unproven one (r1987):
  - after a confirmed update the shipped loader is **staged** as `/loader.nxt` + `/loader.try`; the installed loader starts it (2 counted tries, 180 s firmware watchdog, `boot/uefi/candidate.fi`); only a healthy boot through it (`ota boot` / `ota confirm`, cmdline `ldr=next`) replaces the loaders, keeping `PREVIOUS.EFI`;
  - every loader write is `espfile.place`: temp file, ESP remount, hash read-back, one-sector rename over the target (FAT driver `rename_over`). Gate `loaderupdate` cuts the power at every disk write;
  - a loader **without** probation support (everything before r1987) is never replaced automatically: run `ota system loader osboot` once, with a rescue stick at hand. The old one stays as `\EFI\<dir>\PREVIOUS.EFI` (firmware "boot from file").
  - limits: the OS has no UEFI runtime variable access, so no `BootNext`; a candidate that hangs with a CPU exception or ignores the watchdog needs a manual power cycle (counted); a boot that hangs in the kernel is counted too.
  - `ota system loader osboot|status` does it by hand; there is no way back to Limine.
- Entries not read by osboot: `protocol: efi_chainload` (bootreg entry); the firmware boot menu registration stays a Limine-stick feature.
- One continuous spinner (r2310): the default `bootanim` is now `spinner` (plain logo + eight dots); scenes (`bootanim mix|ignite|...`) are opt-in because they freeze at ExitBootServices. Geometry, fade and anti-aliasing of the dots live in ONE place, `lib/bootanim/spinner.fi`, used by the loader (`boot/common/splash.fi`) and the kernel (`kernel/gfx/bootsplash.fi`). The loader redraws its last frame (`anim.refresh`) and then appends kernel command-line words: `bsy=<permille>` (keep the picture), `bsc=<centre row px>`, `bsf=<last frame>`, `bst=<TSC of that frame>`; a scene gets `bsy` + `bsk=1` (keep the picture, no kernel animation). The kernel leaves the panel alone until login, first-run setup or desktop report their first screen as drawn (`WM_STATE` `WS_SCREEN_READY`; window open animations are off until then): its own drawing goes to a RAM surface (`kernel/gfx/fb/fbhold.fi`), only the spinner is written to the panel. It continues at frame `bsf+1` and logs `fb: boot splash first frame, ms after the loader frame N` (TSC difference). Old loaders send only `bsy`: the kernel then derives the centre from the permille as before.
- Boot-try counter (14.11.2026): with `default_entry` > 1, `/osboot.try` on the ESP counts starts of the trial slot; at 2 failed starts the loader boots entry 1 (docs/AB-KERNEL.md). `tools/abkernel/run.sh`.
## Gate and bench
- `tools/ksplash/run.sh` checks the handoff (loader picture until the desktop, no wipe or black frame, spinner moving, gap in ms, scene kept without a second animation). `tools/bootloader/run.sh` also checks the splash at the default mode, 1920x1080 and 1024x768 (logo pixels vs a PIL area-filter reference, edge sharpness with a blocky 2x counter-proof, spinner moved between two dumps) and with a throttled disk (`OSB_DRIVE_OPTS=,throttling.bps-read=3000000`): spinner moved between three dumps taken while the kernel is being read, identical dumps rejected, frame count vs loader time.
- `tools/bootloader/phases.sh` (RUNS, MARKS): ms from QEMU start to each serial marker, osboot and Limine alternating.
- `tools/bootloader/run.sh` (STICK_IMG/KERNEL optional, else full stick build): login screen via osboot on OVMF q35+EHCI, i440fx+IDE, q35+NVMe; counter-proofs unreadable config line (skipped, kernel starts, warning names the line), missing kernel, missing config (message, return to firmware, no kernel line); `default` beyond the entry count boots entry 1; Limine control stick reaches login without osboot lines.
- `LOADER=osboot bash tools/ovmfboot/run.sh`: the OVMF cases of the ovmfboot gate with osboot (each limine.conf variant converted by mkcfg.py) plus "started by osboot" per UEFI boot; SeaBIOS cases stay on Limine.
- `tools/bootloader/bench.sh` (RUNS, MACH, BUS, WANT): time from QEMU start to `glogin: rect`, osboot and Limine alternating, both timeout 0.
- Former hang after `osum: from module` (i440fx+IDE): not the loader. The test stick carried a kernel without the IDE nIEN fix (c2c2b3da); the same stick hangs at the same line with Limine. The kernel reserves mbi page, module table, modules and map by whole frames, so loader data placement is safe.

## BIOS stage in the installer
- `kernel/user/instbios.fi` loads `/boot/osboot-stage0.bin` (440 B) and `/boot/osboot-stage2.bin` from the root image (built into it by `OSBOOT=1 tools/usbimg/build.sh`); `instkern.gpt_write` puts stage0 into the MBR (parameters at 424: ESP LBA, stage2 LBA 256, sector count, magic) and stage2 at LBA 256. Without those files the installer falls back to the Limine BIOS stages.
- `bash tools/install/bios.sh <image-dir>` (`OSBOOT=1 BOOT_KERNEL_COPY=1 tools/usbimg/build.sh <dir>` first; `DISK_IMG=` reuses an installed disk): install, host-side checks, SeaBIOS (AHCI, IDE) and OVMF boot, counter-proofs with zeroed stage2 / stage0.

## Open
- Logo under BIOS.
