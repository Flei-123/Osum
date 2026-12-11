# tools/stdapps

Gate `stdapps`: every default app (Windows 11 style set) is shipped in the image, listed in the start menu and starts.

- `run.sh` -- entry point. Source check (bundle, INFO, start program), image check (`STDAPPS_IMAGE=<root.img>`) and a QEMU run on the built stick (`STDAPPS_QEMU=1 STDAPPS_STICK=<osum-usb.img>`; `STDAPPS_KEEP=<dir>` keeps the screenshots). Each part has a counter-proof.
- `boot.sh` -- sourced by `run.sh`: boots the real stick under KVM, logs in with the test account, starts each app by name from the start menu and takes a photo.
- The app list lives in `tools/usbimg/stdapps.sh` (`STANDARD_APPS`, extended by `BASE_APPS` in `run.sh`) so `build.sh` and the gate agree.
- Called by: `tools/qa/gates.sh` (gate `stdapps`). Build the image first: `/root/jarvis/bin/heavy bash tools/usbimg/build.sh <out>`.
