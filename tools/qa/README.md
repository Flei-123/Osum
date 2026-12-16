# tools/qa

Quality tooling around the gates: runner tables (`gates.tsv`, `runners.tsv`), `gates.sh`, nightly run and
last-green baseline, red-check against `expected-red.txt`, bisecting, and worktree housekeeping.

- `wtreap.sh` — bulk reaper for merged/stale worker worktrees (dry run by default).
- `safe-wt-remove.sh [--apply] <path>` — remove ONE worktree, only if no worker owns it, no process uses it
  (cwd/fd/argv, incl. `heavy` jobs), it is clean, and HEAD is merged or pushed. Self-test:
  `safe-wt-remove-test.sh`. Call it at the very end of your own run, never from a detached background job
  (incident 10.12. 08:07 UTC: a nohup job removed a worktree a follow-up session was still using).
- `redcheck-test.sh` — self-test of `redcheck.sh`.

Callers: workers, `cron` (`bin/wtclean.sh` is the server-side nightly equivalent). Tests: `safe-wt-remove-test.sh`, `redcheck-test.sh`.
