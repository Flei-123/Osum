# kernel/gfx/fb

The framebuffer: mode/mapping, drawing into the back buffer, flushing to the panel. Entry point for callers is the
facade `gfx/fb.fi` (replaced by `gfx/fb-off.fi` in builds without GUI).

- `fbbase.fi`: state slots and shared constants. `fbdraw.fi`: drawing and hooks of external back buffers.
  `fbflush.fi`: back buffer -> panel. `fbpanel.fi`: init, mode change, rotation/scale, console.
  `fbextwatch.fi`: watchdog for external back buffers.
- `fbhold.fi`: while the boot splash owns the panel, drawing goes to a RAM surface and nothing changes on screen.
  `fboverlay.fi`: the only writes that stay visible meanwhile, and the release.
- `fbadopt.fi`: the panel moves to the scan-out buffer of a loaded display driver (caller `gfx/drm/kmspanel.fi`) and back.
  `fbgrow.fi`: a larger back buffer for a mode change or an adopted panel.

Tests: `fb.selftest*` at boot, gates `tools/ksplash/run.sh` (panel hold), `tools/fbperf`,
`tools/drm/lkpi.sh` (adopted panel under a running desktop).
