#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/gates-counter-test.sh -- a gate that is known red gets no counter run on old main; a newly red one still
# does and still counts. Counter-proof: without the last-green record the known one runs twice.
set -uo pipefail
QA=$(cd "$(dirname "$0")" && pwd)
. "$QA/../lib/summary.sh"
summary_begin QACOUNTER
T=$(mktemp -d); trap 'rm -rf "$T"; summary_guard' EXIT
export GATES_HEAVY=$T/no-heavy GATES_TIMES=$T/times.tsv GATES_LASTGREEN=$T/lastgreen.tsv
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

git init -q "$T/repo"
cd "$T/repo" || exit 1
mkdir -p tools/english tools/known tools/fresh
printf 'import sys\nsys.exit(0)\n' > tools/english/count.py
printf 'echo known >> "%s/runs"; exit 1\n' "$T" > tools/known/run.sh
# green on old main, red once the branch adds `broken`
printf 'echo fresh >> "%s/runs"; [ ! -e broken ]\n' "$T" > tools/fresh/run.sh
git add -A && git commit -qm base
base=$(git rev-parse HEAD)
touch broken && git add broken && git commit -qm break

gates() { # -> $T/log, $T/runs
    : > "$T/runs"
    bash "$QA/gates.sh" --root "$T/repo" --changed --base "$base" --only known,fresh --run > "$T/log" 2>&1
}
runs() { grep -c "^$1\$" "$T/runs"; }

printf 'known\t\t%s\t2026-01-01\n' "$base" > "$GATES_LASTGREEN"
gates; rc=$?
[ "$(runs known)" = 1 ] && ok "the known red ran once" || bad "the known red ran $(runs known) times"
[ "$(runs fresh)" = 2 ] && ok "the new red got its counter run" || bad "the new red ran $(runs fresh) times"
[ "$rc" != 0 ] && grep -q '1 with NEW red' "$T/log" && ok "exactly the new red counts" || bad "wrong verdict (exit $rc)"

rm -f "$GATES_LASTGREEN"
gates
[ "$(runs known)" = 2 ] && ok "counter-proof: without a record the red is re-run" \
    || bad "counter-proof: ran $(runs known) times without a record"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
