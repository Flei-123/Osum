# settingspersist

QEMU gate: the Settings sliders on Taskbar (page 20) and Effects (page 21) must be saved to `/etc/theme.conf`
without the Scheme page (24) having been opened (fix ff6049de0, `setcore.theme_conf_save()`).

- `run.sh` – two boots (this tree and the counter-probe on the parent of ff6049de0 + `rects.patch`), same script:
  drag taskbar slider, drag radius slider, close Settings, halt, read `/etc/theme.conf` via `tools/osum/mkfs.py cat`.
- `check.py` – seed vs. final conf: `taskbar_alpha` changed, `radius` present, `shape`/`dark_scheme`/`accent` kept.
- `rects.patch` – `tbalph`/`efrad` rect reports (mirrors `kernel/user/settings/setrects.fi`) so the old tree can be driven.

Run: `/root/jarvis/bin/heavy bash tools/settingspersist/run.sh [<outdir>]`. Needs ~10 min (two builds).
