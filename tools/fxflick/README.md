# tools/fxflick

Gate `fxflick`: real Firefox (Wayland, CSD) must not flicker while the start menu opens over it (Win key) or while
the pointer moves fast over it.

- `run.sh [workdir] [outdir]` boots Firefox through `tools/linuxapps/csdbar.sh` with desktop, taskbar and launcher
  (`desk`), workdir from `tools/linuxapps/prep-firefox.sh` (default `$FXFLICK_WD` or `/root/fxhp`). Run via
  `/root/jarvis/bin/heavy`, ~7 min.
- `steps.sh` takes 40-screendump bursts: rest, after the Win key, pointer still, pointer moving fast over the page,
  pointer moving fast over the empty tab strip (`movetab`, r1717; `FXFLICK_TABSTRIP_DY` = offset below the window top).
- `judge.py` counts Firefox-window pixels that return to an earlier value inside a burst (A -> B -> A).
- Fixed code: `kernel/user/wayd/wd_paint.fi` `blit_around` + `wd_subpaint.fi` `opaque_cover` (the toplevel repaint
  skips the area its opaque content subsurface repaints). Counter-proof: run on a commit without them, burst `win`
  goes red (~850k px: the whole window flashes black).
