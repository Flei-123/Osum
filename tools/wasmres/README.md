# tools/wasmres

Kernel gate for WebAssembly linear-memory `PROT_NONE | MAP_NORESERVE` reservations
(4 GiB linear space + 2 GiB guard zone) and incremental `mprotect(PROT_READ | PROT_WRITE)` commits.

## Entry point

    /root/jarvis/bin/heavy bash tools/wasmres/run.sh

## Checks

- 6 GiB `PROT_NONE | MAP_NORESERVE` reservation, initial `mprotect(RW)` commit, zero-fill and write verification.
- Uncommitted and guard-zone accesses raise `SIGSEGV`.
- Incremental `memory.grow`-style `mprotect(RW)`, re-guarding with `PROT_NONE`, and overflow length rejection.
- Non-LIFO reservation churn (12 x 6 GiB while holding an anchor) reuses freed gaps inside `[RES_BASE, LAZY_TOP)`.
- Two counter-proof kernels:
  1. Mutant without reservation gap reuse (must fail `nonlifo_reuse_12x`).
  2. Mutant rejecting `res_protect` commits (must fail `commit_initial`).
