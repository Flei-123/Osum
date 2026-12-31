# tools/ctxwin11

Gate `ctxwin11`: right-click menus of the task bar at Windows 11 level (jump list with section titles, app icon, tasks,
recent folders, centred over the icon, keyboard; tray menu of the clock; network, sound and battery have none, see `qstray`). Run `bash tools/ctxwin11/run.sh`;
`CTXWIN11_OUT=<dir>` keeps the screenshots (100 % and 200 %, plus the mutant).
Code under test: `kernel/user/jumplist.fi`, `trayctx.fi`, `taskbar_ctx.fi`, `ctxreg.fi`, `fuiscene/fspop*.fi`.
Related gates: `barctx`, `explctx`, `ctxdismiss`, `taskpreview`, `win11bar`.
