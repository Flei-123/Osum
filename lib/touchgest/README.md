# lib/touchgest

Pure arithmetic gesture state machines for precision touchpads and touchscreens (no hardware/kernel dependencies).

- `gest.fi` touchpad gesture machine: taps, tap-and-drag, drag lock, corner right-click, pinch zoom, 3/4-finger swipe, edge-strip & two-finger scroll with momentum, and `EV_SCROLL_END` lifecycle events.
- `direct.fi` direct-touch (touchscreen) gesture machine.
- `geom.fi` integer square root, signed division, and clamping helpers.
- Callers: `kernel/drv/hid/hidin.fi`.
- Gate: `tools/touchgest/run.sh` (host oracles + negative-control mutants).
