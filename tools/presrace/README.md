# presrace

Gate for r1686 (flicker on focus/app switch): several presenters run at once (frame loop plus
taskbar/app syscalls) and must not show a half composed or stale page.

- Entry point: `run.sh` (QEMU, `-smp 3`). Boot word `wmrace` makes the idle CPUs present too
  (`kernel/ui/wm/wmframe.fi` `race_tick`); the `wmsig` reader counts torn front-page readings.
- Counter-proof: `nopreslock` presents without the compose lock (`wmcompose.present_pending`) and must tear.
- Not covered: the WM_BLIT row copy race (`kernel/sys/sysgui/sysguicomp.fi`), it needs a Wayland client.
- Weak spot: unlocked presenters tore only 3 times in 7625 readings (13.12.), so the counter-proof can
  miss; the gate is `manual` in `tools/qa/gates.tsv` until the race is hit more densely.
