# kernel/diag/feat

Automatic hardware feature ladder: risky hardware features (PSR, DC5/DC6, flip-done IRQ, xHCI runtime PM, standby, ...)
switch themselves on, the system notices when a boot with such a feature fails, blames exactly that feature and switches
it off for this machine. Design and operating notes: `docs/HWFEATURES.md`.

| File | Job |
|---|---|
| `featreg.fi` | the registry: name, mode bit (the old boot word), maturity (`experimental`/`auto`/`default`), milestone kind |
| `feat.fi` | `boot` (command line stage: settle, bans, confirms), `arm_stage` (after `wdt.stage`: arms one feature, only with a running watchdog), `tick` (milestone clock), `fail` (run-time strike), `shutdown`, `retry`, `adopt` |
| `featcmd.fi` | command line: `feat=<name>:on\|off\|auto,...`, `featok=`, `featfirst`, `featbomb=`, `featbombhang` |
| `featstore.fi` | 8 RTC CMOS bytes (0x70..0x77) with the packed state; read before any driver |
| `featfile.fi` | `/var/jarvis/feat.jrn` (+ `feat.bak`): atomic write with read-back, hardware id |
| `featloop.fi` | `restore` (after the root mount, `bootroot.osum`), `loop` (desktop loop), `flush` (shutdown), "try again" request `/tmp/feat.retry` |
| `featreport.fi` | notification card + crash report file when a feature is banned |
| `featrun.fi` | shared run-time state (accessors only) |
| `featview.fi` | `/proc/features` |
| `featinfo.fi` | leaf: the `armed=... on=... banned=...` line that crash and watchdog reports carry |

Pure logic (state machine, journal text format) lives in `lib/hwfeat` so the host oracle runs the same code.

Callers: `init/stage_early.fi` (`feat.boot`), `init/stage_power.fi` (`feat.arm_stage`), `init/bootroot.fi` (`featloop.restore`), `arch/x86_64/trap.fi` (`feat.tick`, timer),
`ui/kgui/kgrun.fi` (`featloop.loop`, `feat.tick`), `sys/sysproc/sysprocid.fi` (`feat.shutdown`, `featloop.flush`),
`fs/procfs/pfreg.fi` (`/proc/features`), `diag/crash.fi` and `drv/wdt/wdt.fi` (report lines),
`drv/gpu/intel/igfallback.fi` (`feat.gpu_failed`) and `igvbl.fi` (`feat.fail` for `vbl`).

Gate: `tools/hwfeat/run.sh` (oracle, mutants, QEMU cases with a deliberately failing probe feature).
