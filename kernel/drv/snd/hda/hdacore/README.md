# kernel/drv/snd/hda/hdacore

Intel HD Audio controller driver, split out of `kernel/drv/snd/hda/hda.fi` (pure move, the main file keeps one-line
wrappers for the exported functions).

- `hda_base.fi`: shared constants, state offsets and register helpers.
- `hda_ctrl.fi`: controller reset, CORB/RIRB command path, codec discovery and widget tree.
- `hda_path.fi`: output path choice, amps, coefficient access, quirks, headphone depop, stream/BDL setup, start/stop, volume, init/resume.
- `hda_jack.fi`: headphone jack auto-mute (poll of pin sense on the audio tick, policy in `lib/hdaquirk/automute.fi`).
- `hda_capture.fi`: capture (ADC) path, ring and position.

Callers: `kernel/drv/snd/audio.fi`, `kernel/drv/snd/mic.fi`, `kernel/fs/procaudio.fi`, `kernel/init/bootaudio.fi`, `kernel/sys/sysbus.fi`, `kernel/pwr/s3dev.fi`.
Gates: `hda`, `hdaquirk`, `audioproc`.
