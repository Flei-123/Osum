# tools/audioproc

Gate for `/proc/audio` (`kernel/fs/procaudio.fi`): HDA controller state, codec identity, output path, EAPD and all pin defaults.
Run: `heavy bash tools/audioproc/run.sh` (QEMU intel-hda + hda-duplex, plus a no-device counter-proof).
