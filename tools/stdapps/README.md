# tools/stdapps

Gate `stdapps`: every default app (Windows 11 style set) is shipped in the image, listed in the start menu and starts.

- `run.sh` -- entry point. Source check (bundle, INFO, start program), image check (`STDAPPS_IMAGE=<root.img>`, optional) and a QEMU start-menu run (`STDAPPS_QEMU=1`, via `tools/design/eh6.sh`). Each part has a counter-proof.
- The app list lives in `tools/usbimg/stdapps.sh` (`STANDARD_APPS`, extended by `BASE_APPS` below) so `build.sh` and the gate agree.
- Called by: `tools/qa/gates.sh` (gate `stdapps`).
