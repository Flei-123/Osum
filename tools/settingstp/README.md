# tools/settingstp

Gates of the Settings Touchpad page (page 30, `kernel/user/settings/setpadpage.fi`, state in `settp.fi`).

- `run.sh` -- QEMU gate `settingstp`: opens the page, expanders, clicks; QEMU has no touchpad, so every control must be greyed with a reason.
- `check.py`, `boolvalues.py` -- judge the serial log of `run.sh`.
- `migrate.sh` -- host gate `settingstpconf`: the 16-key `/etc/touchpad.conf` (with an unchosen `tap2=false`) is migrated on page open.

A device WITH a touchpad must grey nothing on pages 15, 25, 30: `tools/settingscaps/run.sh` renders them with `fake=touchpad,mouse`.
