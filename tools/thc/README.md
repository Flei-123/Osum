# tools/thc — gate for the Intel THC touch/pen driver

- `run.sh [host|all]` — gate `thc` (summary line `THC: N passed, M failed`).
- `host.sh` — host oracle part: builds `oracle.fi` against `lib/thc`, compares it with the independent
  Python model in `oracle.py`, checks that the pen flag constants equal `kernel/bus/drvinput.fi`, runs mutants
  (a sed change to one `lib/thc` file must make the oracle fail).
- `vm.sh` — package build + QEMU: the same module binds QEMU's `edu` device in sim mode.
- `build.sh <outdir>` — signed package `intelthc` (`driver.inf`, `.sig`, `.omod`) and `.drv` bundle; used by
  `tools/drvfeed/publish-drivers.sh`.
- `fixlen.py` — fixes `[u8; N]` string literal lengths in module sources.
- `sl4-descriptor.klog` — report descriptor of the Surface Laptop 4 touch controller as logged by the module on the device (first 768 of 936 bytes); `oracle.py` checks that the scanner finds the IPTS report ids in it (a report table of 16 entries dropped them all).

Library: `lib/thc` (finger decoding: `lib/ipts`, gate `tools/ipts`). Module: `module/store/intelthc.fi` (log lines in `module/store/thcmod/log.fi`). Register/ring facts: `lib/thc/README.md`.
