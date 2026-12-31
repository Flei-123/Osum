# kernel/pwr

Power management: idle states, battery, brightness, system sleep.

System sleep (callers: `sys/sysproc.fi` reboot(RB_SUSPEND), `ui/kgui/kgsvc.fi` standby wish):
- `sleepmode.fi` picks the mode from the firmware: ACPI `_S3` present -> `s3.fi`; otherwise
  screen and backlight off only (safe default: the first real lid close hung the installed Surface
  Laptop 4 in suspend-to-idle). Boot word `s2idleon` opts in to suspend-to-idle (`s2idle.fi`, Modern
  Standby / S0ix), `s2idle` forces it for tests, `nos2idle` vetoes it; a suspend-to-idle that cannot
  start falls back to screen off.
  All return the same `s3.R_*` codes.
  Suspend-to-idle keeps the TCO watchdog armed (`wdt.sleep_guard`/`sleep_feed`), so a hang resets and `/proc/sleep`
  `prev_phase` names the step. Without a caller's alarm it naps (`nap.fi`, boot word `s2check=N`) so the battery
  guard gets to run. Hardware ladder `s2idle` (`diag/feat`, still experimental, opt in with `feat=s2idle:auto`): a
  wake by lid or power button confirms it and lifts the 30 s cap, a dead or broken sleep strikes it.
- `lps0.fi` finds the LPS0 device by `_HID` or `_CID` `PNP0D80` (`acpi/acpiid.fi`) at boot.
- `s2idle.fi` cycle: blank screen, LPS0 `_DSM` (`lps0.fi`), devices to D3 (`s2dev.fi`), park other
  cores (deepest MWAIT), idle until `s2wake.fi` sees a wake source (power button, lid, key,
  RTC alarm), then reverse order. A 2 Hz APIC tick keeps running and feeds the watchdog (re-checks the sources without an SCI,
  runs the 30 s safety cap; word `s2hold` lifts the cap = real standby); devices come back through the S3 resume hooks (`s3dev.fi`).
- `s2rec.fi` holds the counters shown in `/proc/sleep` (`fs/procsleep.fi`).

- `acpisleep.fi` runs the firmware hooks `\_PTS` / `\_WAK` around S3.
- A death inside a sleep is found at the next boot (`sleepmode.recorded` wraps both modes): `sleepphase.fi` keeps the
  step in CMOS (also written by the wake blob, `arch/x86_64/smp.s`), `sleepreport.fi` puts the sleeping kernel's log
  into the RAM bands of `diag/crash.fi` and prints the verdict. Read it in `/proc/s3` (`prev_phase`, `prev_panic`)
  and `/var/crash/<n>.txt`. While drivers are quiesced a panic report stays in RAM and is filed by the next boot.
  A power cycle loses the RAM bands; only the CMOS phase is left then. Test words: see `sleepphase.fi`.

Gates: `s2idle` (this mode, `tools/s2idle/run.sh` + `lid.sh`), `s3`, `s3smp`, `s3dev` (S3 path), `suspend`, `s3acpi`,
`sleeprec` (the record).

Resting (`rest.fi`, the one answer to "is the machine resting"): DARK = standby blank with the lid open, SHUT =
dark under a closed lid. Never set by the idle screen timer or a lid shut on an external monitor. Followers:
`drv/hid/hidin.fi` `admit` (drops pointer reports), driver modules through `k_rest_level` (THC touch parks),
`net/wlan_auto.fi` (search backs off / stops), `ui/wm/wmcompose.fi` (no compositing), `WI_HIDDEN` (Wayland clients stop
drawing). `restlog.fi` writes lid edges, sleep mode and battery to klog, `restload.fi` the busiest tasks while resting.
Boot word `restoff` is the counter-proof. Gate: `tools/rest/run.sh`.

Idle states (ACPI `_CST`):
- `cstparse.fi` reads `_CST` at the `S_POWER` init stage (`init/stage_power.fi`); `cpuvendor.fi` holds the CPUID
  vendor/family and MWAIT hint checks.
- `cstate.fi` keeps the table, the residency governor and the entry methods (HLT, MWAIT, SystemIO read).
  `pwr.idle_wait`, `idlecpu.sleep_here`, and `sched/sched/schedpoll` (`idle_wait`, `quiet_wait`, `sleep_ticks`)
  try `cstate.enter` first and fall back to CPUID leaf 5 MWAIT (`lib/power/mwait.fi`, break-on-IRQ) or HLT when
  no `_CST` is active. Performance profile and CPUs without ARAT stay in C1;
  boot word `nocstates` turns it off. Per-state counters: `/proc/cpus` (`cstN=`).
- Gates: `acpicst` (`tools/acpicst/run.sh`), `idlepower` (host CPU share of an idle desktop).

Zen temperature (`zentemp.fi`): `pwr.read_temp` falls back to the SMN sensor (THM_TCON_CUR_TMP behind PCI 0:0.0,
index 0x60 / data 0x64) when the Intel DTS MSR is missing; `/proc/thermal` shows `source=smn` and the reading core's
`pstate=` (MSR C001_0063).

Zen package power (`amdrapl.fi`): the energy counter MSR C001_029B (unit from C001_0299) gives the mean package power
since the previous read, shown as `pkg_mw=` on the `cpu temp_c=` line of `/proc/thermal` (absent where the MSRs are, e.g. in QEMU).
Idle-power work (fans, battery drain) is judged by this number, not by the `cstN=` request counters of `/proc/cpus`.

Intel package power (`intelrapl.fi`): MSR_RAPL_POWER_UNIT 0x606 plus the energy counters PKG 0x611, PP0 (cores) 0x639 and PP1 (graphics slice) 0x641 give
the mean power since the previous read as `pkg_mw= core_mw= gt_mw=` on the `cpu temp_c=` line of `/proc/thermal` (a domain the CPU lacks is left out; absent in QEMU).
Idle GT power of the Surface (TGL): ~1 W in RC0, ~0.05 W in RC6.

Spare cores: MADT processors beyond `ksproc.MAX_CPUS` are parked by `arch/x86_64/smppark.fi` (C-state port read + HLT,
gate `smppark`), so the idle package can reach its deep states. `/proc/cpus` shows `parked=`.

Task names for debug/net readers (`pmonname.fi`, leaf): `kodbcmd` reads them without importing `pmon`, which would close the import cycle pmon -> idlecpu -> pwr -> gfx -> wm -> netview -> inet -> kodb.

Lenovo Fn keys (`vpc.fi`): `VPC2004` device (`Notify(VPC0, 0x80)` after EC query `_Q04`); reads the 16-bit event word through the
`VPCW`/`VPCR` mailbox like Linux `ideapad-laptop.c`; brightness bit goes into `blchain`, other bits into a key queue (`take_key`) and the
`/proc/hotkeys` ring (`vpc` rows). Gate: `vpclenovo` (real 21DL DSDT). Not yet wired: key queue -> hotkeyd/act consumers, touchpad/rfkill actions.

Power-off (callers: `sys/sysproc/sysprocid.fi` reboot(RB_POWEROFF), `autooff.fi`, `acpi/thermal.fi` critical shutdown):
- `poweroff.fi` `off` runs the steps in Linux `kernel_power_off` order: input providers' `shutdown` hook
  (`inputclass.shutdown_all`; SAM sends display-off), TCO watchdog paused, PM1 status and all GPEs cleared
  (`pm1.clear_all`, `gpe.quiesce_all`), then `power.acpi_off`; the watchdog runs again if S5 did not happen.
- `power.acpi_off` writes PM1x_CNT like ACPICA `acpi_hw_legacy_sleep`: read-modify-write (SCI_EN stays), SLP_TYP first,
  then SLP_EN, and SLP_EN once more after a short wait. `_PTS(5)` is not run: on the Surface Laptop 4 it only writes
  debug port 80 and calls a TPM stub.
- Gates: `s5safe` (S5 reached, exit code 0), `sam` (display-off before the S5 write, case `== 2b ==`).

## PC6 diagnosis (night 6)
- `pmcview.fi`: read-only `/proc/pmc` (PCH PMC at PWRMBASE 0xFE000000: per-IP LTR, LTR_IGNORE, PM_CFG, SLP_S0, PPFEAR). Word `pmcltrign` ignores every LTR (measurement only).
- `pkgcst.fi`: word `pkgnodemote` clears package C-state auto demotion/undemotion in MSR 0xE2 (measurement only).
- Gates: `tools/procids`, `tools/bootwords`; device trial: docs/INTEL-GPU.md 22.8.
