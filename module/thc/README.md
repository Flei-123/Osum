# module/thc — Intel THC Touchscreen Driver (`.omod`)

Loadable driver-store module for Intel Touch Host Controller (THC) touchscreens and styluses.

## Modules

- `intelthc.fi` — `.omod` entry points (`module_init` / `module_exit`), PCI BAR0 MMIO setup, controller quiesce/LTR/mode detection, `k_poll_reg` / `k_poll_unreg` lifecycle, and QEMU `edu` (`1234:11e8`) synthetic DMA-ring harness.
- `thc_regs.fi` — Intel THC PCI ID table (`8086:a0d0`, `a0d1`, `51d0`, `51d1`, `7ad0`, `7ad1`, `7e48`, `7e49`), MMIO register offsets (`intel-thc-hw.h`), QuickSPI/QuickI2C port-type detection, quiesce, status clear, and LTR setup.
- `thc_dma.fi` — PRD ring descriptor table and 16-slot RX DMA buffer management via `k_frames` / `k_frames_free`, RxDMA2 programming, and ring pointer advance.
- `thc_hid.fi` — HID Digitizer (Usage Page `0x0D`) multi-touch and stylus report parser -> `k_input_touch`.

## Build & Test

- Package build: `bash tools/drvfeed/build-thc.sh <outdir>`
- Dry-run feed verification: `bash tools/drvfeed/publish-drivers.sh --dry`
- Gates: `tools/module/run.sh`, `tools/drvstore/run.sh`, `tools/drvstore/hw.sh`, `tools/drvfeed/run.sh`
