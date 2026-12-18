# tools/pcil1ss

Gate `pcil1ss` (`bash tools/pcil1ss/run.sh`, host only, summary line `PCIL1SS: N passed, M failed`).

- `oracle.fi`: one command per stdin line (`P <parent cap> <child cap> <ltr>` plan, `T <us>` threshold encoding), built against `lib/pcie/l1ss`.
- `model.py`: independent Python model of the substate plan (bit fields by divmod, scales from a table).
- `oracle.py`: scenarios (Tiger Lake root port + NVMe, no LTR, one-sided capability, reserved scale, T_POWER_ON tie, scale boundaries, 600 random pairs);
  every answer must equal the model line, plus semantic checks.
- `host.sh`: builds the oracle, runs it, then 17 sed mutants of `lib/pcie/l1ss.fi` that must each turn the oracle red.

Kernel side: `kernel/bus/pcil1ss.fi`; its `/proc/pcie` lines are checked in section 4 of `tools/pcipm/run.sh` (QEMU has no L1SS capability, so only the
word and the per-link lines are proven there; the register effect is measured on the Surface).
