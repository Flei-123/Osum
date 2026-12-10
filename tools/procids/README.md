# tools/procids

Host gate for the /proc node id ranges (r1343: `/proc/cmdline` answered with `/proc/sleep` because the
pfreg registry started at the same id as two new hand-coded globals).

- `check.py` parses `kernel/fs/procfs/pfnode.fi` (G_*/F_* ids) and `kernel/fs/procfs/pfreg.fi`
  (TOP_*/PID_* registry + name tables) and checks: no duplicate ids, `TOP_FIRST == G_LAST + 1`,
  `PID_FIRST == F_LAST + 1`, `F_TASK` right after the PID registry, `SMAPS_SUB`, name counts and uniqueness.
  Optional args: `check.py <pfnode.fi> <pfreg.fi>`.
- `run.sh` is the gate (`procids` in `tools/qa/gates.tsv`): the real tree must pass, 5 mutations must fail.
- Runtime counterpart: `tools/unterbau/t_procglobal.c` (reads /proc/cmdline, /proc/filesystems, /proc/audio,
  /proc/sleep and the /proc listing in QEMU).
