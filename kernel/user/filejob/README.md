# kernel/user/filejob

Helper module of `kernel/user/filejob.fi` (the non-blocking copy/move/delete job runner).

- `runstate.fi` — per-job `Runner` state (roots, open fds, directory-walk stack) and the
  stack helpers (`push_dir`, `next_dirent`, `close_runner_fds`). Knows nothing about progress
  accounting; slots are index-aligned with `transfer.jobstate` queue jobs.

Callers: only `filejob.fi`. Tests: `tools/exptransfer/run.sh` (copies a real directory tree).
