# tools/ksplash

Gate for the loader -> kernel boot splash handoff (OVMF + screendump series).

- `run.sh`: needs `KSPLASH_KERNEL=<osum.mb>`; cases `spin`/`default` (kernel spinner continues the loader ring), `scene`
  (loader scene kept, no second animation), `off` (counter-proof `bsy=0`).
- `check.py`: `<permille> <ppm...>` (moving/clean), `layout <permille> <loader.ppm> <kernel.ppm>` (same ring, nothing else
  changed), `lit <ppm>` (screen not cleared).

Code: `boot/uefi/splashword.fi` (words), `kernel/gfx/bootsplash.fi`, `lib/bootanim/spinner.fi`.
