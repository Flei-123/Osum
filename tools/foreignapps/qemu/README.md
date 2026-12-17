# tools/foreignapps/qemu

QEMU gate `foreignappsqemu` (`bash tools/foreignapps/qemu/gate.sh`, run it through `/root/jarvis/bin/heavy`):
a real Debian package (`galculator_2.1.4-1.2_amd64.deb`) goes through the converter to an opk, is staged by the real
`/bin/lxapp` together with `runtime-glibc-debian13`, opens a window, and is uninstalled again.

| file | job |
|---|---|
| `gate.sh` | host side: build kernel + `lxapp`, convert the deb, build/reuse the runtime, boot the guest, screenshot, verdict |
| `guest.sh` | guest side (busybox sh): install without runtime (counter-proof), install runtime, start the app, uninstall, count leftovers |
| `boot.sh` | guest init hook: starts `wayd`, then `guest.sh` |

Inputs (env): `FA_WORKDIR` (Alpine GUI base, `tools/linuxapps`), `FA_DEB`, `FA_RUNTIME_DIR`, `FA_OUT` (kept: serial log,
`window.png`), `FA_INSTALL_WAIT`, `FA_PAINT_WAIT`. Skips (exit 0) without the Alpine base or qemu.

Do not add `fremdtrace` to the guest command line: it prints every syscall on the serial port and makes the 85 MB
runtime install several times slower. Related: `tools/foreignapps/run.sh` (host part), `tools/unpack/run.sh`.
