# s3acpi

Gate for the `_S3_` sleep package behind module-level `If`/`Else` in real firmware tables, and the screen-off fallback when S3 is absent.

- Entry: `tools/s3acpi/run.sh [new-kernel.mb] [old-kernel.mb]` (or `tools/qa/gates.sh --only s3acpi --run`).
- Code under test: the AML loader's module-level code (`kernel/acpi/amlmod.fi`, `aml.fi` `run_module_code`) and `kernel/sched/susp.fi` (reads `_S3_` from the held namespace; there is no separate table scanner).
- Section 1: replays `hp-827d`, `surface-laptop-4`, `amd-server` (`tools/acpi/real`) in QEMU against the new kernel; `hp-827d` also against a counter-proof kernel whose loader never queues module-level `If` terms.
- Section 2: iasl-compiled synthetic SSDTs (Else + nested If, false If, predicate in a later table, statement and method-call predicate) plus the same counter-proof.
- Section 2b: `amlsoak` (300 polls) on `hp-827d` proves 0-byte AML heap growth (`amlev.fi` reuses `NK_NAME` slots in place for scalar stores), with a counter-proof that exhausts the 1 MiB heap.
- Section 3: boots the window server with `-global PIIX4_PM.disable_s3=1` and `standby --wish`, expects reply 5 (screen off) and the `S3 not supported by firmware` log line.
