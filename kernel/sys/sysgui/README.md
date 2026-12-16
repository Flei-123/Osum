# kernel/sys/sysgui

GUI syscalls (display, window manager, compositor, tiles, plug-ins, accessibility). `kernel/sys/sysgui.fi` keeps the export block and
one-line wrappers; the bodies live here.

- `sysguidisp`: display get/set (night light, picture, backlight routing, `blockb` shared-page guard).
- `sysguiwm`: window-manager helpers (damage, trust, owner checks, window lists).
- `sysguicomp`: compositor calls, blit, thumbnails, shm fds.
- `sysguitile`: tile bind/config/do/get and screenshot calls.
- `sysguiplug`: plug-in grant/register, key typing.
- `sysguiact`: plug-in actions/info, desktop apply.
- `sysguiwmcall`: `wm_call` dispatcher (one big switch, kept whole).
- `sysguiax`: accessibility calls (dump/press/push) and float checks.

Callers: the syscall table via the wrappers. Gates: `barscene`, `fsrobust`, `wmheads`, `desktop`.
