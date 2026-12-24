# tools/startlogo

Gate `startlogo`: the start-button mark (`kernel/user/taskbar/tbstartlogo.fi`) is rendered from vector
at the real device size, not a small bitmap pixel-replicated by an integer factor.

- `run.sh` -- the gate (size check, sharpness vs reference, counter-proofs). `SL_CAPTURE=<dir>` measures
  existing captures (use captures of an old tree: must be red). `SL_KEEP=<dir>` keeps the screenshots.
- `capture.sh` -- boots the icon-only taskbar at scale 1, 2, 3 and a 60 px bar (QEMU, via `heavy`).
- `source.py` -- start button and boot picture must match `assets/brand/mark.svg` (`--selftest` = counter-proof).
- `measure.py` -- compares the crop with an 8x8-supersampled render of the same artwork (`--block K` = counter-proof).
- `scene.txt` -- boot script (one screenshot of the desktop).

Related: `docs/ui-system.md`.
