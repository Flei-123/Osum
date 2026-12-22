# tools/wasmres

Kernel gate for large `PROT_NONE` address reservations: WebAssembly linear memory (4 GiB linear space + 2 GiB guard
zone, incremental `mprotect` commits) and the pattern Chromium/V8 (Electron apps) use at start.

## Entry point

    /root/jarvis/bin/heavy bash tools/wasmres/run.sh

## Checks

- 6 GiB `PROT_NONE | MAP_NORESERVE` reservation, initial `mprotect(RW)` commit, zero-fill and write verification.
- Uncommitted and guard-zone accesses raise `SIGSEGV`.
- Incremental `memory.grow`-style `mprotect(RW)`, re-guarding with `PROT_NONE`, and overflow length rejection.
- Non-LIFO reservation churn (96 x 6 GiB while holding an anchor) reuses freed gaps inside `[RES_BASE, LAZY_TOP)`.
- Chromium pattern: an oversized probe is refused with ENOMEM, 228 GiB of pools are reserved and committable up to their
  last page, `MAP_FIXED | PROT_NONE` decommits, `madvise` works on reserved ranges.
- Three counter-proof kernels:
  1. Mutant without reservation gap reuse (must fail `nonlifo_reuse`).
  2. Mutant rejecting `res_protect` commits (must fail `commit_initial`).
  3. Mutant without the decommit path (must fail `decommit_fixed`).
