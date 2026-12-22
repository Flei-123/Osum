# tools/ksplash

Gate: one boot animation from the loader to the desktop (OVMF + screendump series).

- `run.sh`: builds kernel and stick itself (`KSPLASH_KERNEL`, `KSPLASH_STICK` reuse existing ones). Cases
  `default` (logo stays, spinner moves, desktop replaces it directly), `scene` (loader scene kept, no second
  animation), `diag` (slow-boot stick diagnostics appear, the splash stays), `scenediag` (same over a kept loader scene), `ramback` (external back buffer / Intel `igback` path: flips wait for handover), `off` (counter-proof `bsy=0`: the cleared screen must be rejected).
- `check.py`: `capture` records every screen state outside the spinner box, `judge` accepts loader picture followed
  by the desktop and nothing else.

Code: `boot/uefi/splashword.fi` (handoff words), `kernel/gfx/bootsplash.fi`, `kernel/gfx/fb/{fbhold,fboverlay}.fi`
(panel hold), `lib/bootanim/spinner.fi`. The handover is `WM_STATE WS_SCREEN_READY`, sent by `glogin`, `oobe` and `desktop`.
