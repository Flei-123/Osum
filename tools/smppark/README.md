# tools/smppark

Gate for `kernel/arch/x86_64/smppark.fi`: MADT processors beyond `ksproc.MAX_CPUS` are sent to a park loop
(`ap_park` in `kernel/arch/x86_64/smp.s`: C-state port read + HLT) instead of staying in the firmware state.

- `run.sh` — QEMU with 16 vCPUs, counter-proofs with 8 vCPUs, `nosmp`, and no SSDT. Run via `/root/jarvis/bin/heavy`.
- Entry in `tools/qa/gates.tsv` (`smppark`).
