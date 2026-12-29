# tools/settingspreview

Pictures of the real Settings app (`kernel/user/settings.fi`) in about a second per page, without booting QEMU.

```
bash tools/settingspreview/run.sh <page>... | all [mode=light|dark] [res=1280x800] [scale=1|1.5|2] [lang=en|de] [out=<dir>] [settle=<ms>]
```

Page numbers come from `kernel/user/settings.d/settings.pagemap`. Output: `<out>/page-<N>.png` and `page-<N>.log`
(default `<out>` = `settingspreview-out/` in the repository root). All pages take about 3 s on 64 cores.

## How it works

Nothing of the app is copied or stubbed at source level. `settings.elf` is built by `tools/sync/build.sh` exactly like the
image build and then runs on the Linux host:

| file | role |
|---|---|
| `src/osumrun.c` | loader: maps the ELF at its OrientOS addresses (`user.ld`), builds the argument block, `chroot`s into the fixture tree, installs a seccomp filter that turns every guest system call into `SIGSYS` |
| `src/emu.c` | the fake kernel's front door: routes each call to `wm.c`, `bus.c` or the host kernel (the ABI is Linux's, so file I/O, `mmap`, `futex`, ... are passed through) |
| `src/wm.c` | one-window server: `WM_CREATE`, `WIG_BLIT` / shared memfd, `WM_INFO`, screen size, scale; dumps the window as PPM once the app has gone quiet |
| `src/pointer.c` | scripted pointer: `pointer="<x>,<y>,<buttons> ..."` (environment `OSUMRUN_POINTER`), one step per 40 ms once the page is quiet, positions outside the window allowed; the picture is taken after the last step (gate `tools/sliderhold`) |
| `src/bus.c` | fixed answers for system info (clock), network / keyboard / display queries, audio |
| `fixture.sh`, `mkfixture.py` | the file tree the app sees: the same fonts, `/etc/theme.conf`, schemes, shapes, locale messages and app registry the QEMU audit image (`tools/design/audit.sh`) carries |
| `topng.py` | PPM to PNG, failure report |

The picture is taken when no `WM_DAMAGE` / `WIG_BLIT` arrived for `settle` ms (default 400), or 2 s after the first paint if the
page repaints forever (`OSUMRUN_BUSY_CAP_MS`). `OSUMRUN_TRACE=1` logs every damage rectangle, `=2` every file the guest opens
(this is how to find a missing fixture file).

## Tools

- `check.sh` -- gate (~10 s): three pages, dark mode, grey-text look, sorted directory listing against a crop of a real QEMU picture (`reference/`), all 40 pages render.
- `compare.py <preview.png> <qemu picture> <out-prefix>` -- finds the app window inside a QEMU frame and reports offset, differing share, mean difference; writes a side-by-side and a diff image.
  Measured 2026-12-16 (pages 0, 1, 20, 24 (then the scheme page) at 1280x800, light, grey text): 99.2 to 100 % identical pixels, 0.03 % above tolerance 24 (the mouse cursor and the window's rounded bottom corners, both added by the compositor).
- `fake=<list>|all` -- hardware the fake kernel reports (default: none, so pages show their "not available" states). Names: `wifi` (an adapter that is connected and sees three more networks: `/proc/wlan`, `/etc/wlan.conf`, network state),
  `wifisaved` (with `wifi`: the network is saved but `/proc/wlan` has no `conn` line, so it is not connected), `net`, `touchpad`, `touchscreen`, `mouse` (`/proc/inputdevs`, `/proc/inputdiag`), `wififail` (alone: a bound adapter whose last join failed, `fail=eap-no-method`), `tpoldconf` (alone: the 16-key `/etc/touchpad.conf` with `tap2=false`), `moldconf` / `mfalseconf` (alone: `/etc/mouse.conf` with `accel=0` of the pre-checkbox writer / `accel=false`), `sleep` (`/proc/sleep` mode s3), `battery`, `lid`, `profile` (power table answers in `src/bus.c`),
  `backlight`, `gfx`, `multihead` (display table), `audio`, `mic` (audio table), `usbnet` (`/proc/usbnet`: the USB tethering row of the Network page appears). `tools/settingscaps` renders pages with none and with `all`.
- `fake=nonet` -- the kernel answers no network query (CAP_NET missing): every net-needing control must be greyed with its reason. Not part of `all`.
- `fake=bt` -- a Bluetooth adapter with paired and found devices. Environment: `OSUMRUN_ALPHA=1` keeps the window's transparency (PAM instead of PPM; `tools/panelpreview` lays the popup over a picture with it).
- `text=lcd` -- sub-pixel text as on real hardware; the default `grey` is what a VM (and so the QEMU gate) draws.

## Differences from the QEMU gate (`tools/settingsui`)

- The preview shows the app window only: no compositor title bar, frame, shadow, rounded window corners, mouse cursor, wallpaper or taskbar. Hover highlights from the guest's pointer are absent.
- Services behind the action bus (`settingsd`, update, reset, remote control) are not answered, so those pages show their "unavailable" state.
- No Wi-Fi / Bluetooth / sound / battery hardware: the same "not found" states QEMU shows.
- The clock is fixed (2026-01-14 10:30 UTC+1), uptime and memory figures are constants.
- Pages are opened with the `page=<N>` start argument, not by clicking through the navigation.

## Fixtures and trace

The guest runs as root inside `chroot` on a per-page copy of the fixture tree in a `mktemp` directory (removed on exit), so state files the app
writes never leak between pages or into the host. Cache (runner binary, `settings.elf`): `~/.cache/settingspreview/<repo-hash>/`.
