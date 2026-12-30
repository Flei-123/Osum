# Hardware features: automatic ladder

Risky hardware features used to need a boot word and somebody to test them. Now they switch themselves on, one per boot,
and the system switches a feature off again for this machine when a boot with it fails. Code: `kernel/diag/feat`,
`lib/hwfeat`. Gate: `tools/hwfeat/run.sh`. Status of a running system: `cat /proc/features`.

## Registry (`kernel/diag/feat/featreg.fi`)

One row per feature: name, mode bit (= the old boot word, still the manual "on"), maturity, milestone.

| Feature | Boot word | Maturity | Why |
|---|---|---|---|
| `psr` | `intelgpupsron` | auto | ran clean on the Surface (`psr_on=1`) |
| `dc` | `intelgpudc` | auto | ran clean on the Surface (dc5 counts) |
| `vbl` | `intelgpuvbl` | auto | QEMU gate `intelgpukernel` clean; not measured on a device yet |
| `xhcirpm` | `xhcirpm` | auto | QEMU gate `xhcipm` clean; not measured on a device yet |
| `s2idle` | `s2idleon` | experimental | watchdog armed during sleep, confirmed by a lid or power button wake; not proven on a device yet |
| `pkgnodemote` | `pkgnodemote` | experimental | never measured |
| `pmcltrign` | `pmcltrign` | experimental | never measured |
| `probe` | - | experimental | test feature of the gate, crashes on purpose (`featbomb=`) |

Maturity: `experimental` = only by hand (the word, or `feat=<name>:auto`); `auto` = the system arms it; `default` = always on.
The touch power saving (`intelthc` v7/v8) is a store driver without a boot word and is not part of the registry yet.
Adding a feature: one constant and one row in each table of `featreg.fi` (at most 8 rows, `featstate.MAX_FEATURES`).

## Boot words

- the bare feature word (`intelgpupsron`, ...): manual on. No journal, no strikes, no ban: the person who types it owns the risk.
- `feat=<name>:on|off|auto[,...]` (several `feat=` lists allowed): `off` beats everything, `auto` puts an experimental feature on the ladder.
- `featoff`: the whole ladder stays out of the way (no mode bit touched, nothing armed).
- `featok=<seconds>` milestone window (default 300), `featfirst` arm even on an empty CMOS store, `featbomb=<s>` with `featbombhang` / `featbombfail` for the probe.

## What happens at a boot

1. Command line stage (`feat.boot`, after the word parser, before any driver): read the CMOS store (8 bytes, `0x70..0x77`, magic + check byte).
   If the previous boot armed a feature and did not end with an orderly shutdown, that feature gets a strike (reason: panic, watchdog, unclean). The second strike bans it.
2. Banned features are switched off, `confirmed` and `default` ones on, manual ones left alone. In safe mode nothing is touched.
3. Right after the watchdog stage (`arm_stage`, `init/stage_power.fi`, before any stage reads a mode bit): at most ONE feature that is neither confirmed nor banned is armed (`arming <name>` is written to the store before the driver runs). One suspect per boot.
   **Only when the watchdog is armed.** Without it (word `nowdt`, `wdt=off` or `wdt=0`, no TCO chip, chip set-up failed) a hang would not become a reset and the machine would stay dead until somebody holds the power button, so nothing is armed:
   the serial/boot log says `feat: held back, no watchdog running: <name>`, `/proc/features` shows `arming held_no_watchdog` and the candidate stays `pending` (no strike). Confirmed and manual features are not affected.
4. Milestone: the desktop (or, headless, the syscall counter) kept moving for `featok` seconds -> `ok <name>`: confirmed for good, strikes forgiven. A clean shutdown before the milestone is no strike.
5. Run-time checks count as strikes too, without a reboot: `igfallback.trigger` (flip timeout, vblank timeout, dead registers, stuck flip) blames the armed GPU feature (psr/dc/vbl), else a confirmed PSR; `igvbl` reports its permanent fallback (8 flips without interrupt, storm, dead registers) for `vbl`. The second strike bans the feature at once (mode bit off, notification, report); drivers keep their own fallback.
6. Ban: notification card, crash report `reason: feature banned` in `/var/crash` (crashd uploads it), `/proc/features` shows `status=banned reason=...`. Panic and hang reports carry `features: armed=... on=... banned=...` (`armed-before:` in the watchdog report).
7. "Try again": `echo <name|all> > /tmp/feat.retry` (read at boot and by the desktop loop every 2 s). The Settings page for this is not built yet.

Hangs become reboots through the TCO watchdog (`kernel/drv/wdt`, default 60 s, resets the machine) and the hang detector (`diag/hang.fi`); the next boot sees the unclean end and strikes the armed feature.

## Storage (deviation from the first sketch)

The state is read before any driver runs, so it cannot live in a file: it is the packed u64 in 8 CMOS bytes (`featstore.fi`). The durable copy is `/var/jarvis/feat.jrn`
(93 bytes, fixed layout, FNV-1a checksum, hardware id from SMBIOS; the previous generation stays as `feat.bak`; write = temp file, read back, swap).
It restores bans when the CMOS lost its content and carries the failure reasons. An ESP file was not used: the kernel only reaches the ESP through the OTA mount
(write-protected, retries, minutes of stalls on machines without the expected disk), which cannot run at a point where it helps. A boot with an empty or damaged CMOS store arms nothing.
Limits: a power cut right after arming looks like a hang and costs a strike (two are needed for a ban; a milestone forgives); the journal cannot rescue a ban for the very first boot after a CMOS reset.

## Not done yet

- Settings page "Hardware features" with a button (needs the settings ids gate; `/proc/features` and `/tmp/feat.retry` are the interface for now).
- Run-time hooks exist for the GPU only (flip/vblank timeouts, vbl fallback). xhcirpm, standby and the package C-state words have none; they rely on the boot-level ladder.
- Device test: nothing here was run on the Surface (offline). The first boots after the OTA arm `psr`, then `dc`, `vbl`, `xhcirpm` one per boot.
- Standby: milestone is `MS_EVENT` (one complete sleep cycle calls `feat.ok_event`); stays experimental until a wake is proven on a real device.
