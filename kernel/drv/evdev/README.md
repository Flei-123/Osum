# kernel/drv/evdev

Linux input devices (`/dev/input/event*`, `/dev/uinput`).

- `evdev.fi`: device table, capability bitmaps, one event ring per open descriptor, grab/revoke.
- `uinput.fi`: devices built by a program (UI_DEV_SETUP or the legacy write).
- `evsrc.fi`: the built-in keyboard (tap in `drv/hid/kbd.fi` `on_code`) and pointer (tap in `drv/hid/ps2m.fi` `apply`).
  `evsrc-off.fi` replaces it when `tools/module/build.sh` builds `ps2m.fi` as a module, which cannot reach evdev.

Callers: `sys/sysinput.fi` (system calls), `devmodel/devsync.fi` (registry, /sys, udev).
Access: keyboards and pointers are root-only (0660); joysticks are open to apps. A labelled app needs the
`input` right for anything else.
Test: `bash tools/devmodel/run.sh`.
