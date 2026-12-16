# lib/bt

Pure, kernel-independent Bluetooth protocol and Settings UI state libraries.

- `hci.fi`, `ble.fi`, `l2cap.fi`, `att.fi`, `gatt.fi`, `gattmem.fi`, `gattreq.fi`, `gattsel.fi`, `hog.fi`: HCI, BLE advertising/connection, L2CAP, ATT/GATT, and HID-over-GATT protocol logic. `hci.fi` also owns the scan device table: fixed-size records with a last-seen stamp; a full table evicts the nameless, longest-unseen entry and never a pinned one (HID class, bonded peer).
- `lesmp.fi`, `smpcrypto.fi`, `bond.fi`, `session.fi`: BLE SMP pairing, key derivation, `/etc/btbond` storage format, and link session state machine.
- `intel.fi`, `intelload.fi`: Intel BT firmware naming (TLV `ibt-<cnvi>-<cnvr>`, legacy `ibt-<variant>-<hw_rev>-<fw_rev>`, SfP/WsP `ibt-<variant>-<dev_revid>` from Read Boot Params) and chunked loader state machine.
- `realtek.fi`: Realtek (RTL8852A/B/C over USB, Lenovo 0bda:4853) chip match, firmware/config file names (`rtl_bt/rtl8852bu_fw.bin`), ROM-version command and the 0xFC20 download fragments (252 bytes, index wrap, end bit) as Linux `btrtl.c`. Not yet wired into a driver. Oracle: `tools/bt/oracle_realtek.fi`.
- `rtlpatch.fi`: Realtek RTBTCore v2 firmware image parser (sections, ECO selection, priority order, key id, project id) as Linux `btrtl.c`. Oracle: `tools/bt/oracle_rtlpatch.fi`.
- `bredr.fi`, `bredrev.fi`: Classic (BR/EDR) HCI command builders (create/accept/reject connection, link key reply, authentication, encryption, remote name, SSP IO capability/user confirmation, scan enable) and event parsers (connection, authentication, encryption, remote name, link key notification, SSP events). Inquiry stays in `hci.fi`.
- `l2sig.fi`, `l2chan.fi`: L2CAP BR/EDR signalling PDUs (connection, configuration with MTU option, disconnection) and a channel table state machine for the dynamic PSMs SDP `0x0001` and AVDTP `0x0019`.
- `sdpde.fi`, `sdp.fi`: SDP data element walker and the Service Search Attribute client (request builder, response parser extracting the A2DP Sink `0x110B` AVDTP PSM and version).
- `avdtp.fi`, `avdtpcap.fi`: AVDTP signalling (Discover, Get Capabilities, Set Configuration, Open, Start, Suspend, Close) and SBC capability parse/selection.
- `sbchdr.fi`, `a2dprtp.fi`: SBC frame header and frame length arithmetic, A2DP RTP media packet packer/validator. No SBC encoder yet (next step).
- `uistate.fi`: Pure parser for `/proc/bluetooth` (devices, link, session state, `bond` lines; never the keys) with the row model of the Settings page (visible/mine/state) and the `/dev/btctl` command builder used by `kernel/user/setbt.fi`.
- Gates: `bash tools/bt/run.sh` (host oracles + mutants), `bash tools/bt/qemu.sh`, `bash tools/bt/settings.sh`.
