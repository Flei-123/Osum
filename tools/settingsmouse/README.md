# tools/settingsmouse

Gate for the Mouse page of Settings (page 15) reading an old `/etc/mouse.conf`.

- `migrate.sh` host preview (`tools/settingspreview`, no QEMU): a file with `accel=0` (level written before the "Enhance pointer precision" box) is turned on once and stored; `accel=false` (box unticked) and a missing file store nothing; the tree before the change is red.
- Code: `kernel/user/settings/setmouse.fi` (`mouse_file_legacy_accel_off`). Fakes: `moldconf`, `mfalseconf` in `tools/settingspreview/fixture.sh`.
- Related: `tools/settingstp/migrate.sh` (same idea for `touchpad.conf`), `tools/ptrcfg` (kernel side of `accel=`).
