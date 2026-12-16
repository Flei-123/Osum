# tools/qa/hwfx

Measurement helpers for real devices (via the bridge, `tools/qa/hw_walk/bridge.py`).

- `fxdev.py <device> <url> <out> [seconds]` — samples uptime/`ps`/meminfo on the device once per second
  while Firefox is started from the start menu, plus screenshots from the host. Start menu coordinates
  are for 2496x1664 (Surface); pass others as extra args.
- `appwalk.py <device> <out> [apps]` — starts each preinstalled app with `/bin/sh -c "/bin/<app> ... &"`,
  screenshots it, writes `walk.txt`, kills only the processes it started.

- `qemuwalk.sh <osum-usb.img> <out> [apps]` — same walk in QEMU (start-menu search + photo per app) when the devices are unreachable; needs a stick built with `tools/usbimg/build.sh`.

QEMU pair measurement (Linux vs Osum) lives in `tools/linuxapps/prof/fxpair.sh`; `20261213-fxmeas-files/agg.py`
in the reports folder aggregates its serial logs (begin->png, png->exit).

Pitfall: a bridge job can block the device helper for 10+ minutes (see roadmap, Bridge); keep jobs small and
do not queue more while one is running (`/bridge/why?device=ID` shows `running_job`).
