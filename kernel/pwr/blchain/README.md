# kernel/pwr/blchain

Backlight control chain. `kernel/pwr/blchain.fi` keeps the export block and one-line wrappers.

- `blbase`: shared statics.
- `blcore`: register/ACPI/PWM access and plausibility checks.
- `blact`: actions (set percent, key/notify handling, restore, firmware force).
- `blself`: boot self test.

Gates: `blchain`, `backlight`.
