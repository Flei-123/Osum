# tools/tetherinst

Gate `tetherinst`: USB tethering (Android RNDIS gadget from `tools/usbredir/usbdev.py`, plugged in after boot) on a
full GUI boot under OVMF q35 with xHCI.

- `run.sh` — cases `live` (stick as USB storage), `installed` (stick installed beside a foreign GPT disk with `dualcli`,
  installer boot words applied, booted from NVMe), `slow` (installed, INITIALIZE answered after 1500 ms).
  Needs an image directory from `tools/usbimg/build.sh` with `BOOT_KERNEL_COPY=1` (`BAU=<dir>`, otherwise it builds one).

Script-boot gates (`usbrndis`, `usbredir`) start from clean memory and cannot see bugs that depend on dirty frames.
