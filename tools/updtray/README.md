# tools/updtray

Gate `updtray`: the update tray item. `bash tools/updtray/run.sh` (QEMU, `UPDTRAY_OUT=<dir>` keeps the pictures).
Checks the bar icon (inked, centred, fUi UPDATE glyph), tooltip (hover, translated `@key:text`), right-click menu, left click
opening Settings > Updates, with counter-proofs (no registry line, special glyph switched off).
Code under test: `kernel/user/sysupd/updtray.fi` (publisher in settingsd), `kernel/user/trayapps.fi` (tooltip keys),
`kernel/user/taskbar/paint/tbpupdate.fi` (glyph).
