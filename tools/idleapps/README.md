# tools/idleapps

The desktop programs (taskbar, desktop, starter, deskicons) must not burn CPU while another window animates (r50).
They sleep in `WM_WAIT` (`kernel/ui/wm/wmwait.fi`, `uisys.wait_events`) until an event for their windows arrives.

- `run.sh` -- gate (QEMU, via `bin/heavy`): `kernel/user/animwin.fi` animates, which counts their wakeups over 30 s; counter-proof
  boot word `nowmwait`.
- `compare.py` -- on real hardware: watts and CPU per program from two read-only snapshots, before and after.
