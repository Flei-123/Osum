# tools/haltpoll

Gate for adaptive AP halt polling (`kernel/pwr/haltpoll.fi`, `kernel/pwr/idlecpu.fi`, `kernel/sched/sched/schedrun.fi`).

- Entry point: `bash tools/haltpoll/run.sh` (registered in `tools/qa/gates.tsv` as `haltpoll`).
- Method: builds the kernel (`--stufe 0`) and invokes `tools/speedcmp/abwords.sh` (`SMP=4`, alternating A/B/B/A boots pinned to one quiet shared-L3 CPU domain) comparing `nohaltpoll` against default halt polling on `vfork_exit_wait` and `thread_create_join` (limit `< 0.95` median ratio).
- Counter-proof: runs `nohaltpoll` vs `nohaltpoll` (must stay `>= 0.95`); passing `HALTPOLL_WORDS=nohaltpoll` also forces the main check red.
