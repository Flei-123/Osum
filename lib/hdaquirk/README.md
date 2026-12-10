# lib/hdaquirk

Pure quirk table for HD-audio codecs (no hardware access). Rows are keyed by codec id and the codec subsystem id
(verb 0xF20, same key as Linux `SND_PCI_QUIRK`); `plan_build` returns the op list the driver executes.

- Entry point: `kernel/drv/snd/hda/hda.fi` (`apply_quirks`, runs on every init and resume, before the output path).
- Add a quirk: append ops to `ops`, add a row to `rows` (generic rows before subsystem-specific ones, `ANY` = wildcard), bump `ROWS`.
- `automute.fi`: pure headphone auto-mute policy (pin sense bit, speaker pin control + EAPD, headphone pin control, jack usability); applied by `hdacore/hda_jack.fi`.
- `pinpick.fi`: pure pin ranking from the BIOS pin defaults: output (speaker > headphone jack) for `hda_ctrl.pin_score`, capture (plugged jack mic > internal mic > empty jack) for `hda_capture.cap_pin_score`.
- No row for Conexant 14f1:2008 / HP 103c:827d: Linux has none either (see `docs/HP-DRIVER-STATUS.md` section 4).
- Observability: `/proc/audio` lines `subsys`, `quirks` (bit r = row r matched), `quirkops`, `jackpin`/`jackroute`/`jackplug`/`jackchgs`.
- Tests: `tools/hdaquirk` (host oracle + mutation controls), `tools/audioproc` (QEMU `/proc/audio`).
