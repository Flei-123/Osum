# tools/settingsui

Gate `settingsui`: opens every Settings page in the design-audit guest, takes one picture per page and checks the serial log.

- `run.sh` -- entry point. Splits the page list round-robin over `SETTINGSUI_SHARDS` guests (default 4), starts one
  `shard.sh` per guest through `heavy` (own slot each), merges serial logs and pictures, runs the checks and `tools/settingsfit`.
- `shard.sh` -- one guest: builds the drehbuch for its pages and runs `tools/design/audit.sh` until the script ends.
- Knobs: `SETTINGSUI_PAGES="0 34"` (subset, page-count checks then fail), `SETTINGSUI_SHARDS=1` (single guest, ~40 min),
  `GUEST_HALT`, `DRIVE_WATCHDOG`, `AUDIT_TIMEOUT`.
- Page walk steps come from `tools/settingsnav/steps.py`.

For a picture of a page in seconds (no QEMU, no heavy slot) use `tools/settingspreview` (same `settings.elf`, host runner); this gate stays the reference for window chrome, bus services and navigation by clicks.
