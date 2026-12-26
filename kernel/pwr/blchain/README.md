# kernel/pwr/blchain

Backlight control chain. `kernel/pwr/blchain.fi` keeps the export block and one-line wrappers.

- `blbase`: shared statics.
- `blcore`: register/ACPI/PWM access and plausibility checks.
- `blact`: actions (set percent, key/notify handling, restore, firmware force) and `panel_off`/`panel_on`: the only path that may drive the backlight to 0 (called by `pwr.blank`/`pwr.unblank`; the slider and Fn keys keep `MIN_PCT`).
- `blact.k_of` answers with the level that was asked for as long as the hardware reading has not changed since; panels round to
  their own steps and sliders must not jump because of that.
- `blself`: boot self test.

Gates: `blchain`, `backlight`.
