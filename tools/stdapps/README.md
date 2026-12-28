# tools/stdapps

Gate `stdapps`: the delivered image offers exactly the fixed programs and system tools of `tools/pkginv/plan.tsv`.

- `run.sh` -- entry point. Source check (bundles the image would get, with counter-proofs), image check (`STDAPPS_IMAGE=<public root.img>`) and a QEMU run on a built stick (`STDAPPS_QEMU=1 STDAPPS_STICK=<osum-usb.img>`; `STDAPPS_KEEP=<dir>` keeps the screenshots).
- `boot.sh` -- sourced by `run.sh` and `tools/qa/hwfx/qemuwalk.sh`: boots the real stick under KVM, logs in with the test account, starts each app by name from the start menu and takes a photo.
- The program list of the full image is `tools/usbimg/progs.sh`; `build.sh` filters it through the plan for the delivered image.
- Called by: `tools/qa/gates.sh` (gate `stdapps`).
