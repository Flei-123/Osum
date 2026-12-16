# darksync

Gate for the one system colour scheme (light / dark / auto).

- Source of truth: `mode=` in `/etc/theme.conf`, registered as `display.scheme` in `etc/settings.schema`;
  written only through `kernel/user/colorscheme.fi` (Settings > Personalization and the Quick Settings tile).
- Every theme user polls `/etc/theme.conf` (`thload.theme_poll`), so a write is the change event.
- `run.sh`: one QEMU boot via `tools/design/audit.sh`; `check.py` judges serial lines and taskbar /
  Settings pixels, plus two counter-proofs (swapped pictures, log without `settings: scheme mode=`).
- Run: `/root/jarvis/bin/heavy bash tools/darksync/run.sh [<outdir>]`
