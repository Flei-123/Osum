# bootconf gate

Checks the two boot-config transforms the OTA tooling runs on the ESP:

- `kernel/user/bootconf.fi`: arms slot B in `osboot.cfg` (`default 2` plus an `(update)` entry B, always a fresh copy of entry 1 so the trial boot keeps its boot words such as `safeauto`). Reference: `reference.py`, test program `bootconftest.fi`.
- `kernel/user/bootmigrate.fi`: one-time conversion of a legacy `limine.conf` (plus the options of an old `osboot.cfg`) into `osboot.cfg`. Reference: `migrate_reference.py`, test program `bootmigratetest.fi`.

Run: `heavy bash tools/bootconf/run.sh`. Every case is compared byte for byte with the Python reference; `hp-limine.conf` is a real legacy menu used as migration input, `hp-osboot.cfg` its converted form.
