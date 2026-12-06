# tools/bt

Bluetooth checks for `lib/bt` and `kernel/drv/bt`.

- `run.sh`: host oracles (`oracle*.fi`) for the HCI, LE, GATT, HoG, SMP and Intel loader libraries, plus mutation controls that must turn them red.
- `qemu.sh [case...]`: kernel runs against the USB Bluetooth gadget model (`tools/usbredir/btmodel.py`, `btperi.py`, `btintel.py`). Intel cases: `intel` (legacy HrP bootloader, AX201), `inteltlv` (TLV bootloader), `intelunshipped` (firmware file absent).
- `mkibtfw.py`: builds the synthetic `ibt-*.sfi` used by the Intel cases; no vendor blob is stored in git.
- `fetchfw.sh`: downloads the pinned real firmware (`tools/usbimg/btfw.tsv`) into `/root/fw-cache/bt`; `tools/usbimg/btfw.sh` feeds it to `build.sh`.
- `settings.sh`: Settings page checks.
