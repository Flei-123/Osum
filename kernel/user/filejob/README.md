# kernel/user/filejob

Helper modules of `kernel/user/filejob.fi` (the non-blocking copy/move/delete job runner).
`filejob.fi` keeps the public API, the job queue and the per-root state machine (`step_run`);
everything below is one focused concern.

- `runstate.fi` — per-job `Runner` state (roots, open fds, directory-walk stack) and the
  stack helpers (`push_dir`, `next_dirent`, `close_runner_fds`). Knows nothing about progress
  accounting; slots are index-aligned with `transfer.jobstate` queue jobs.
- `treescan.fi` — bounded pre-scan that counts items and bytes for the progress totals.
- `chunkcopy.fi` — one file copy in 32 KiB chunks (open, chunk, finish with times and mode).
- `paths.fi` — `basename_of`, `file_size_safe`.

Callers: `filejob.fi` (and `explorer/exptransfer.fi` for `paths.basename_of`).
Tests: `tools/exptransfer/run.sh` (real copy, move, trash and permanent delete in a QEMU guest).
