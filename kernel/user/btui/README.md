# kernel/user/btui

Bluetooth for the programs that show it: the Settings page (`setbt.fi`) and the quick settings panel (`qspanel/qpbt.fi`).

- `btlink.fi` reads `/proc/bluetooth` into `bt.uistate`, sends the commands to `/dev/btctl` and keeps what the last one led to
- `btwords.fi` name, kind and state of a device in the user's language

Look and rows belong to the caller. Tests: `tools/bt`, `tools/settingspreview` (`fake=bt`), `tools/panelpreview`.
