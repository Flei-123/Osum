# kernel/sched/proc

Per-task address spaces: page tables, demand faults, copy-on-write, mmap ranges, fork copies and swap.
`userrun` skips the mapped part of a user buffer for `procfault.user_ok`.
Entry points: the page fault path (`procfault`), the mm syscalls (`procrange`, `procspace`), fork (`proccopy`).

Rules for every change to a live page table entry:

- Read, decide and write an entry under `mmlock.demand_lock`; several CPUs run threads of one space.
- Never make an entry temporarily empty to rewrite it: a sibling fault would see an unmapped page.
- A new frame behind a present entry goes through `procspace.install_frame` (read-only, TLB shootdown, then writable).
- A frame is freed only after no CPU can still hold a translation to it.

Tests: `tools/unterbau` (`t_cowflush`, `t_forkintact`, `t_cowfork`, `t_cowprivate`, `t_lostwrite`, `t_mmaprace`, `t_tlbshoot`).

- `procfmap.fi`: page table marker of a shared file mapping that has no page yet (`docs/MMAP-SHARED.md`).
