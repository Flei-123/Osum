# kernel/drv/snd/hda/hdacore

Intel HD Audio controller driver, split out of `kernel/drv/snd/hda/hda.fi` (pure move, the main file keeps one-line
wrappers for the exported functions).

- `hda_base.fi`: shared constants, state offsets and register helpers.
- `hda_ctrl.fi`: controller reset, CORB/RIRB command path, codec discovery and widget tree.
- `hda_path.fi`: output path choice, amp/volume, stream and BDL setup, quirks, headphone pin handling.
- `hda_capture.fi`: capture (ADC) path, ring and position.

Callers: `kernel/drv/snd/*` (mixer, PCM layer), `kernel/init` stage code, `kernel/fs/procfs` (`/proc/audio`).
Gates: `hda`, `hdaquirk`, `audioproc`.
