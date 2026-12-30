# settingspersist

QEMU gate: a switch on Taskbar (page 20) and one on Effects (page 21) must be saved to `/etc/theme.conf` without the
Scheme page (24) having been opened (fix ff6049de0, `setcore.theme_conf_save()`).

- `run.sh` - one boot: "clear bar" on, window shadow on, close Settings, halt, read `/etc/theme.conf` from the image with
  `tools/osum/mkfs.py cat`. Before the boot the judge is tried on an unchanged file and on one that lost its fields:
  both must be red.
- `check.py` - seed vs. final file: `taskbar_clear` and `shadow` on, `shape`/`dark_scheme`/`accent` kept.

Run: `/root/jarvis/bin/heavy bash tools/settingspersist/run.sh [<outdir>]`.
