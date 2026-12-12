# tools/touch

Gate `touchptr` (`run.sh`): QEMU with the window server's GUI stage held (`wmhold`, fonts disk). Boot word `touchinj`
replays a fixed two-finger script (`kernel/drv/hid/hidtouchsim.fi`) into `hidin.touch_raw`; the QEMU monitor then moves the mouse.

- Pointer: `wm: pointer hidden by touch` once, `wm: pointer shown by mouse move` once. Counter-proofs: without `touchinj` never hidden; without mouse moves never shown again.
- Callers: `kernel/ui/kgui/kgstage.fi` (hold loop), `kernel/drv/hid/hidin.fi` (`touch_contacts`), `kernel/ui/wm/wmcursor.fi`.
