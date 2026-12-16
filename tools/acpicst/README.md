# tools/acpicst

Gate for ACPI `_CST` idle states (`kernel/pwr/cstparse.fi`, `kernel/pwr/cstate.fi`).

- Entry point: `bash tools/acpicst/run.sh` (run through `/root/jarvis/bin/heavy`).
  `ACPICST_IMG=<osum.mb>` skips the kernel build.
- `asl/cst.asl`: Zen-style `_CST` (C1 FFH, C2/C3 SystemIO port reads), injected with `-acpitable`.
- `asl/nocst.asl`: counter-proof, same processor device without `_CST`.
- The `.aml` files are rebuilt with `iasl` when missing.
- Registered as gate `acpicst` in `tools/qa/gates.tsv`.

What it checks: table parsing (FFH C1 on Zen falls back to HLT, SystemIO states kept), governor choice
(short idle -> C1, long idle -> deepest, performance profile -> C1), real idle entries on the BSP, and the
counter-proofs: pre-Zen AMD drops C3, `nocstates` turns the table off, no `_CST` / no SSDT gives `cst: none`.
