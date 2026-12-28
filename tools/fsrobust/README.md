# fsrobust

Crash and damage tests for OFS under QEMU. Entry point: `run.sh`
(`FSR_LAEUFE`, `FSR_PAR`, `FSR_SKIP_LIMITS` shorten a run).

- `crash.sh` + `check.py`: kills while ring 3 writes; files stay consistent.
- `ordered.sh` + `ordered_check.py`: kills against the data=ordered promises.
- `order.sh` + `order_check.py`: write log at the block device; data flushed
  before every commit record (a kill test cannot show this).
- `rename.sh`, `wrace.sh`, `r200.sh`, `slowdisk.sh`, `corrupt.py`: single cases.

Promises and their limits: `docs/OFS-JOURNAL.md`.
