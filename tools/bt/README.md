# tools/bt

Bluetooth checks for `lib/bt`, `kernel/drv/bt`, and `kernel/user/setbt.fi`.

- `run.sh`: host oracles (`oracle*.fi`, including `oracle_uistate.fi`) for HCI, LE, GATT, HoG, SMP, Intel loader, Settings UI state parsing/command building, and the Classic BT stack (`oracle_classic`, `oracle_l2`, `oracle_sdp`, `oracle_avdtp`), the device table under a crowd (`oracle_crowd`: eviction, pinning, last-seen), plus mutation controls that must turn them red.
- `qemu.sh [case...]`: kernel runs against the USB Bluetooth gadget model (`tools/usbredir/btmodel.py`, `btperi.py`, `btintel.py`). Intel cases: `intel` (legacy HrP bootloader, AX201), `inteltlv` (TLV bootloader), `intelwsp` (8265 WsP: Read Boot Params, `ibt-12-16.sfi`), `intelunshipped` (firmware file absent). `intelhogstall`: bulk IN stalls across the firmware boot (Surface AX201, r1733), pairing must still receive ACL data; counter-proof = old kernel stays at rx 0. `lecrowd`: 70 nameless random advertisers fill the 64-entry device table, a HID mouse found afterwards must still be listed.
- `hog` also checks the `bleacl` line (tx ok, tx fail, tx errno, rx, completed, credits) of /proc/bluetooth.
- `mkibtfw.py`: builds the synthetic `ibt-*.sfi` used by the Intel cases; no vendor blob is stored in git.
- `fetchfw.sh`: downloads the pinned real firmware (`tools/usbimg/btfw.tsv`) into `/root/fw-cache/bt`; `tools/usbimg/btfw.sh` feeds it to `build.sh`.
- `settings.sh [case...]`: QEMU Settings Bluetooth page checks (`full`, `none`, `de`, `ble`, `pair`, `crowd`, `connfail`, `pairfail`) testing Power, Scan, BLE Connect/Disconnect, Pair/Bond/Forget, and error feedback.
