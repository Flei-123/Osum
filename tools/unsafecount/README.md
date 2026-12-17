# tools/unsafecount

Phase 0 "unsafe counter + ratchet" (docs/research/OS-ARCHITECTURE-PLAN-2026-12.md): counts per tracked `.fi` file
inline asm blocks (`asm(`) and raw pointer sites (`ptr(`, `peek*`, `poke*`, `store<N>(`, `load<N>(`, `unsafe {`).
Comments and string literals are ignored. It also counts code lines of the core substrate
(`CORE_PREFIXES` in `count.py`; `kernel/core/` does not exist yet) and prints them against the 25000-line target.

- `count.py [root]` prints the full per-file report as JSON.
- `ratchet.py [--update]` compares with `baseline.json`: any per-file or total increase fails; a decrease passes and
  asks for `--update` (which never writes a higher value).
- `run.sh` is the gate `unsafecount` (row in `tools/qa/gates.tsv`) with counter-proofs on a throwaway repo.

Callers: gate runner / nightly. Tests: `bash tools/unsafecount/run.sh`.
