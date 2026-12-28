# tools/qsfui

Gate `qsfui`: the quick settings panel (`kernel/user/qs.fi`, `kernel/user/qspanel/`) in QEMU.

- `run.sh`: scale 1 dark and scale 2 light, one boot each. Tiles, sliders and pages act, keyboard, six theme switches keep the look.
- `check.py`: judges the panel's own box report (`qs:` lines, `qspanel/qpreport.fi`) against the mockup's measures and the pictures
  against the boxes; `--shift` is the counter-proof.
- `live.sh`: the brightness follows while the slider is held; counter-proof `/etc/qsnolive`.

Click targets (`qskachel<N>`, `qsbat`, `qsoff`, `qspw<N>` ...) are the tables `PANEL_*` of `tools/design/drive.py`.
