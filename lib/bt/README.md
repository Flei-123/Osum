# lib/bt

Pure, kernel-independent Bluetooth protocol and Settings UI state libraries.

- `hci.fi`, `ble.fi`, `l2cap.fi`, `att.fi`, `gatt.fi`, `gattmem.fi`, `gattreq.fi`, `gattsel.fi`, `hog.fi`: HCI, BLE advertising/connection, L2CAP, ATT/GATT, and HID-over-GATT protocol logic.
- `lesmp.fi`, `smpcrypto.fi`, `bond.fi`, `session.fi`: BLE SMP pairing, key derivation, `/etc/btbond` storage format, and link session state machine.
- `intel.fi`, `intelload.fi`: Intel BT firmware naming and chunked loader state machine.
- `uistate.fi`: Pure parser for `/proc/bluetooth` + `/etc/btbond` and `/dev/btctl` command builder used by `kernel/user/setbt.fi`.
- Gates: `bash tools/bt/run.sh` (host oracles + mutants), `bash tools/bt/qemu.sh`, `bash tools/bt/settings.sh`.
