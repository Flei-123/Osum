# tools/bindrescue

Gate `bindrescue`: a display driver that hangs or fails while it takes the boot display over must not need the reset
button, and a healthy but slow one must not restart the machine. Test drivers (`module/store/disp{fail,hang,freeze}.fi`,
shared `testlib/`) claim the display and move the scanout away on QEMU's standard VGA, `dispslow.fi` only takes long;
the load command comes over a fake bridge (`tools/bridgerecon`).

- `run.sh` the gate: two boots per case (load -> unattended restart; next start: package locked, picture back, bridge
  helper signed in, crash report), the watchdog case (q35: the bind deadline ends before the TCO watchdog), the slow
  case, plus counter-proofs. Needs root (network namespace); `OSUM_KEEP_TMP=1` keeps logs.
- `screen_state.py` names a screendump `dead`, `picture` or `blank`.

Covered code: `kernel/diag/bindwatch.fi`, `kernel/diag/hang.fi`, `kernel/bus/drvrescue.fi`, `kernel/bus/drvguard.fi`,
manifest `bind=manual` (`kernel/bus/drvinf.fi`), watchdog timeout (`kernel/drv/wdt/wdt.fi`).
