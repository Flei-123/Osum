# tools/lowbatt

QEMU gate of the low-battery guard (`bash tools/lowbatt/run.sh`, gates.tsv row `lowbatt`).

- `run.sh` -- boots with init, drives the battery to 9 % and 5 %, expects warning, countdown, a real ACPI S5 power-off
  and a clean disk; counter-case: mains during the countdown.
- `asl/battery.asl` -- ACPI battery and adapter whose values come from the COM2 scratch register.

Host test of the decision itself: `tools/power/lowbatt_host.fi` (run by `tools/power/run.sh`).
