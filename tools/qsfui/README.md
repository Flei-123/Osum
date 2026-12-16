# tools/qsfui

Gate `qsfui`: the quick settings panel (`kernel/user/qs*.fi`, `kernel/user/qsnet/`) in QEMU.

- `run.sh`: layout at scale 1 (dark) and 2 (light): equal cells, labels under the plates, slider and tile clicks, keyboard. Reads the panel's own serial report with `check.py`. Also runs `look.sh`.
- `look.sh` + `look.py`: the Windows 11 look as pixel checks. One uniform plate per tile, nothing behind the label, icon ink and on-accent contrast (>= 4.5) on active tiles, icon buttons without box at rest, slider value equal to the system value, battery button opens the power page. Counter-proof: the tree before the change (`QSLOOK_OLD`) must go red.
- `live.sh`: the brightness slider applies the value while the button is held.
- `netcheck.py`, `script*.txt`: network page and scripts for `tools/design/eh6.sh`.

Callers: `tools/qa/gates.sh`. Serial lines come from `report_layout` in `kernel/user/qs.fi`; the click targets `qsbat`, `qsmute`, `qspw<N>` live in `tools/design/drive.py`.
