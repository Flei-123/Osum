# lib/touchgest

Pure arithmetic gesture state machines for precision touchpads and touchscreens (no hardware/kernel dependencies).

- `gest.fi` touchpad gesture machine: taps, tap-and-drag (double tap, keep the finger down and move = left button held; a lifted drag stays held 200 ms so the finger can be set down again, `release_pending` tells the driver to keep calling `tick`), drag lock, corner right-click, pinch zoom, 3/4-finger swipe (fires once per touch, then distance steps), edge-strip & two-finger scroll with momentum, and `EV_SCROLL_END` lifecycle events.
- `direct.fi` direct-touch (touchscreen) gesture machine: tap, long tap (right click), drag, two-finger scroll/pinch, 3-finger swipe, and one-finger pan (the driver marks a touch with `set_pan_zone` when it starts inside a window's client area; opt `O_PAN`).
- `swipe.fi` step arithmetic of a swipe that keeps going after it fired, shared by `gest.fi` and `direct.fi`. Gate: `oracle_swipe.fi` (also the tap-and-drag lift-off).
- `pan.fi` one-finger pan velocity + inertia (fixed point, exponential slow-down); `direct.fi` drives it (`P_PAN`, `P_FLING`, `tick`).
- Touchscreen scroll output: `direct.fi` emits `EV_SCROLL` (exact pixel delta per frame, also while the inertia runs) and `EV_SCROLL_END` (once per scroll run: fingers up without inertia, inertia died out, or a new finger stopped it). `hidin.fi` hands these to the window server on the touchpad's 1/16 px scroll channel. `EV_WHEEL` (whole notches) is still emitted for hosts that only know the mouse wheel; the kernel driver no longer uses it.
- `gestmap.fi` gesture id -> action mapping for three/four finger gestures: gesture ids (`G_SWIPE3/4` + direction, `G_TAP3/4`), swipe presets (off, apps, desktops, audio, custom), the Settings dropdown order of actions (`ui_action_at`, `tap_action_at`), tap sensitivity / right-click zone tables. Action ids are `gest.A_*`; the driver executes them through `kernel/drv/hid/gestact.fi`. Gate: `tools/touchgest/oracle_map.fi`.
- `geom.fi` integer square root, signed division, and clamping helpers.
- Callers: `kernel/drv/hid/hidin.fi`.
- Gate: `tools/touchgest/run.sh` (host oracles + negative-control mutants).
