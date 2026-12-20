# tools/battest

Gate for the battery time estimate ("3 h 20 min left" / "full in 1 h 5 min").

- `host.fi`: host test of `lib/power/battest.fi` (smoothing, constant-voltage taper, nothing shown right after a plug change,
  placeholder values, the Surface 83 % field case).
- `check.py`: static ratchet. No second place may compute remaining*60/rate; ACPI `_BST`, SAM and static-table sources must feed
  `batt.feed_estimate`; SAM changes must raise `EV_BATT`/`EV_AC` and `TC_BAT` events must poke an immediate read.
- `run.sh`: runs all of it plus negative controls (doctored linear estimator, second calculator, a source that stops feeding).

Callers: `tools/qa` gate `battest`. Code under test: `lib/power/battest.fi`, `kernel/pwr/batt.fi`, `kernel/acpi/acpiev.fi`,
`kernel/drv/hid/sam/sambat.fi`, `kernel/drv/hid/sam/sam.fi`.
