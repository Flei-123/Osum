# batteryguard

Low battery: warn, warn urgently, count down, power off. ONE place decides.

- Decision (pure, host-tested): `lib/power/lowbatt.fi`. Thresholds: `power.battery.warn` / `power.battery.shutdown`
  in `etc/settings.schema`, stored in `/etc/power.conf`; urgent lies halfway between them.
- `guard.fi` -- called from `/bin/powerd` (a system service started by init, so it runs locked and signed out).
  Reads the kernel's one battery view (`SYS_PWRGET`: ACPI and SAM alike), posts notifications, powers off through
  `powercmd.shut_down()`, the same way as the power menu.
- `notice.fi` -- the running countdown in `/run/lowbatt.sec`; shown by `taskbar/tbosd.fi` and `lockstatus.fi`.

Tests: `tools/power/run.sh` (decision), `tools/lowbatt/run.sh` (QEMU, ACPI battery, real S5).

Try it on a device without draining the battery (on battery, `level` = the current percentage):
set Settings > Energy > "Warn at battery level" to `level + 1`; the warning appears after about 25 s.
The countdown threshold is capped at 10 %, so it only shows once the battery really is that low.
