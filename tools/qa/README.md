# tools/qa

Quality tooling around the gates: runner tables (`gates.tsv`, `runners.tsv`), `gates.sh`, nightly run and
last-green baseline, red-check against `expected-red.txt`, bisecting, and worktree housekeeping.

- `wtreap.sh` — bulk reaper for merged/stale worker worktrees (dry run by default).
- `safe-wt-remove.sh [--apply] <path>` — remove ONE worktree, only if no worker owns it, no process uses it
  (cwd/fd/argv, incl. `heavy` jobs), it is clean, and HEAD is merged or pushed. Self-test:
  `safe-wt-remove-test.sh`. Call it at the very end of your own run, never from a detached background job
  (incident 10.12. 08:07 UTC: a nohup job removed a worktree a follow-up session was still using).
- `inventory.py` — gate inventory (runtime, pass rate, flake proxy, last find, dead/duplicate flags) from the existing run
  history; writes `docs/GATE-INVENTORY.md` + `docs/gate-inventory.tsv`. Feeds `tools/ci/select.py`.
- `redcheck-test.sh` — self-test of `redcheck.sh`.
- `bisect-gate.sh GATE GOOD [BAD]` — blames a commit only for a red that repeats on BAD and is green on GOOD.
  It reads the gate's verdict, not the exit code of `gates.sh` (a commit is always "preexisting red" against
  itself). Self-test: `bisect-gate-test.sh` (gate `qabisect`).
- `gates-jobs-test.sh` — `gates.sh --jobs N` keeps its limit (gate `qajobs`).
- `lastgreen.py` — which gate was last green or red on which main commit (`~/.cache/osum-gates/lastgreen.tsv`).  Nightly and the
  counter runs of `gates.sh` write it.  `lastgreen.py known-red <base>` lists the gates that are red on main: a selection by path
  leaves them out, `gates.sh --known-red` or `--only` runs them, nightly re-checks a seventh of them every day.
- `gates-counter-test.sh` — counter runs and the known reds (gate `qacounter`).
- `nightly.sh` — run by `systemd/` from `origin/main`; its helpers come from the tested commit. Full logs of red gates stay
  in `<reports>/<stamp>_nightly-logs/` (`GATES_RED_LOGS`) for two weeks.

Callers: workers, `cron` (`bin/wtclean.sh` is the server-side nightly equivalent). Tests: `safe-wt-remove-test.sh`, `redcheck-test.sh`.
