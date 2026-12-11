# Kernel A/B (r104) -- finding, 15.10.2026

## What exists
- `kernel/lib/ab.fi` + `/system/TRIAL` (old name `/system/ERPROBUNG` is still read; generation file `/system/CURRENT`, old `/system/AKTUELL`; opk/ota write the new names and remove the old file, ab_boot rewrites whichever exists in place; a slot-B kernel older than this change only knows the old names): trial counter for the USERLAND generation (3 boots without `opk trial ok` -> previous generation). Gate: `tools/update/run.sh` section 4, `tools/ota/run.sh`.
- `ota boot` / `ota watchdog`: confirm after a healthy desktop, reboot on a hang.

## What does NOT exist: a kernel that fails before `ab_boot`
Needs a boot counter that lives OUTSIDE the kernel being tried. Checked 15.10.2026:
- Limine 9.6.7 (`vendor` binaries in OrientOS repo): no boot-once, no counter. Config strings: DEFAULT_ENTRY, TIMEOUT, ... no ONCE/NEXT.
- No kexec in the kernel (`grep -ri kexec kernel` empty).
- UEFI `BootNext` needs runtime-services SetVariable: not used by the kernel.

## Options (ranked)
1. Tiny EFI selector app as the first Limine/firmware entry: reads `\EFI\orientos\AB` (counter + slot), increments, chainloads Limine with `limine-a.conf` or `limine-b.conf` (two Limine copies, each with its own kernel file `osum-a.mb` / `osum-b.mb`). Kernel clears the counter after a healthy boot (needs FAT write from ring 3 = installer code path). UEFI only; BIOS keeps userland-only rollback.
2. Kernel-side flip: the trial kernel (slot B) writes `default` back to A in the ESP `osboot.cfg` when `ab_boot` sees 3 failed tries. Covers kernels that reach `ab_boot` only (same limit as today, but for kernel changes).
3. BootNext via UEFI runtime variables (needs runtime services in kernel).

Recommendation: 2 first (small, KVM-testable: broken kernel that panics after ab_boot), 1 for the early-death case.
Not started: both need ESP writes from the running system and a two-slot installer layout.

## Status 15.10.2026 (W-UPDATE2): option 2 built
- `ab.esp_flip` (kernel/lib/ab.fi): when `ab_boot` rolls the generation back (attempts used up), the kernel mounts the ESP of its boot disk on `/mnt` (first GPT EFI/FAT32 partition of the root device), looks for a line `default N` at a line start in `/osboot.cfg` and rewrites the digit to `1` (ONE byte = one sector write), then unmounts (FAT sync). Serial: `ab: esp: default_entry set to 1`; other outcomes: `no gpt`, `mount failed`, `no limine.conf`, `no default_entry`, `default_entry is 1`.
- Arming a slot B is NOT automated yet: nothing writes `osum-b.mb` / `default 2` / the matching `/system/ERPROBUNG` (that is the OTA kernel-update path, ring 3 needs an ESP write). The kernel half is measured with a hand-armed disk: `tools/abkern/run.sh`.
- Limits unchanged: only kernels that reach `ab_boot` are caught (a kernel that dies earlier still needs option 1, the EFI selector). Single-digit `default_entry` only.

## Status 14.11.2026 (W-HP-FALLBACK9): option 1 built inside osboot
- `boot/uefi/trycount.fi`: when the default entry is not entry 1, osboot reads `/osboot.try` (one digit + newline) on the ESP, boots entry 1 when the digit is >= 2 (`osboot: trial slot failed, falling back to slot 1`), else writes digit+1 and boots the default entry. The count happens before the kernel runs, so kernels that die before `ab_boot` (panic, reset, hang) are covered.
- Reset: `ota` (`otatrial.counter_reset`) writes `0` when it arms the trial (`su_conf_arm`), when it promotes (`su_conf_unarm`) and when it finds the trial lost on slot 1 (`su_finish`, which also puts `default_entry` back to 1 and writes `/var/log/ota-rollback.log`).
- `ab_boot` turns on `crashrestart` (M_PANICBOOT) for every trial attempt so a panic resets after 20 s; the NMI hang detector (default on) resets after a hard hang. Both end in a power cycle that osboot counts.
- `ota boot` health: `desktop` running needs `taskbar` too (when `/bin/taskbar` exists).
- Gate: `tools/abkernel/run.sh`. Limit: UEFI only; BIOS loader has no counter.


## Status 10.12.2026: trial guard independent of the desktop
- Finding (HP 8108): the kernel trial was promoted without `ota confirm` by the health check: `ota boot` (spawned by `kgui.desk_start`) -> `cmd_boot` -> `cmd_bestaetigen` -> `su_finish(false)` after `healthy=` s (60) with desktop+taskbar (+ bridge answered when paired). `opk trial ok` prints `trial confirmed for <gen>` even when the trial was confirmed already, so a later manual `ota confirm` looks like it did something.
- Gap: `ota boot` is the only thing that restarts an unhealthy trial, and it only exists once the desktop starts. A trial kernel that boots but never brings up the desktop stayed on slot B until someone power-cycled.
- Fix: `kernel/init/bootguard.fi` spawns `/bin/ota trialguard` right after init/the first shell whenever `/system/SYSPENDING` exists. `ota/apply/oaguard.fi` ends as soon as the pending note is gone or the running kernel is not the pending one; otherwise it restarts after `guard=` s (`ota set guard N`, default 600, min 20). The restart is a normal boot attempt: osboot counts it, `ab_boot` counts it, the limit puts slot 1 back.
- Gate: `tools/osupdate/run.sh` section 27 (OSU_SECS=27), counter-proof = the same section on the tree before the guard (the unconfirmed trial stays up).
- Limit: the guard restarts even in the middle of a late manual `ota confirm` (kernel copy B->A) if that starts just before the deadline; with the default 600 s this needs a confirm after ~9.5 minutes.


## Status 11.12.2026: restart that skipped the trial (Surface, dual-boot)
- Finding (Surface 8359): `ota system apply bg` staged the trial, the user restarted from the start menu, `ota` then logged "trial kernel was rolled back, update dropped" and klog showed the OLD session: osboot never booted slot B. Cause: Windows on the ESP makes `winboot.scan` force the boot MENU; the menu path of `pick_entry` skipped `trycount.guard`, so the trial was neither forced nor counted, and any menu choice of entry 1 looked like a failed trial to `su_finish`.
- Loader (`boot/uefi/main.fi pick_entry`): a pending trial (`default` is not 1, `osboot.try` below the limit) now takes the hidden path even when the menu is forced; a key press (window >= 1.5 s) still opens the menu so Windows stays reachable, and choosing another entry gives the counted try back. With the trial used up the menu preselects entry 1.
- ota (`oakernel.trial_never_tried`): old kernel running + `osboot.try` = 0 + `default 2` still in `osboot.cfg` = the loader never tried slot B -> the update stays pending (log line "restart did not boot the trial kernel (not tried), update kept"). A counted try (`osboot.try` >= 1) with the old kernel running is still "tried and failed" -> dropped.
- The loader on the ESP was never refreshed once it was osboot: `otaloader.switch_to_osboot` now also replaces the ESP loaders when the shipped `/usr/share/osboot/osboot.efi` differs (prints `loader: osboot updated`), so this fix reaches installed machines with the next update (the first update after it still boots with the old loader).
- Gates: `tools/abkernel/run.sh` sections 7/8 (menu mode counted, pre-fix loader never counts), `tools/osupdate/run.sh` section 28 (not tried -> kept, counted try -> dropped).
