#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/gates-counter-test.sh -- a gate that is known red gets no counter run on old main, and a selection by path leaves it
# out; a newly red one still runs twice and still counts. Counter-proof: without the last-green record the known one runs twice,
# and that run is what puts it on the record.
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
mkdir -p tools/english tools/known tools/fresh tools/late
printf 'import sys\nsys.exit(0)\n' > tools/english/count.py
printf 'echo known >> "%s/runs"; exit 1\n' "$T" > tools/known/run.sh
# green on old main, red once the branch adds `broken`
printf 'echo fresh >> "%s/runs"; [ ! -e broken ]\n' "$T" > tools/fresh/run.sh
# out of time on both sides: says nothing about the gate
printf 'echo late >> "%s/runs"; exit 124\n' "$T" > tools/late/run.sh
git add -A && git commit -qm base
base=$(git rev-parse HEAD)
touch broken && git add broken && git commit -qm break
broken=$(git rev-parse HEAD)
export GATES_MANIFEST=$T/gates.tsv
printf 'gate\ttier\tneeds\tpaths\tsource\tnote\n' > "$GATES_MANIFEST"
printf '%s\tquick\t-\tbroken\tmanual\t-\n' known fresh >> "$GATES_MANIFEST"

run_gates() { # option... -> $T/log, $T/runs
    : > "$T/runs"
    bash "$QA/gates.sh" --root "$T/repo" --changed --base "$base" "$@" --run > "$T/log" 2>&1
}
gates() { run_gates --only known,fresh; }
field() { python3 -I "$QA/lastgreen.py" field "$1" "$2"; }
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
[ "$(field known first_red)" = "$base" ] && ok "the counter run put it on the record" || bad "not recorded: $(field known first_red)"
[ "$(field fresh last_green)" = "$base" ] && [ -z "$(field fresh first_red)" ] && ok "a green counter run is recorded as green" \
    || bad "fresh: green=$(field fresh last_green) red=$(field fresh first_red)"

run_gates
[ "$(runs known)" = 0 ] && [ "$(runs fresh)" = 2 ] && ok "a selection by path leaves the known red out" \
    || bad "selection by path: known ran $(runs known), fresh $(runs fresh) times"
grep -q '^known red on .*: known$' "$T/log" && ok "... and says so" || bad "the left-out gate is not named"
run_gates --known-red
[ "$(runs known)" = 1 ] && ok "--known-red runs it" || bad "--known-red ran it $(runs known) times"

run_gates --only late
[ "$(runs late)" = 2 ] && [ -z "$(field late first_red)" ] && ok "a run out of time is not recorded as red" \
    || bad "late ran $(runs late) times, first_red=$(field late first_red)"

record() { printf '%s\t%s\n' "$1" "$2" > "$T/verdict"; python3 -I "$QA/lastgreen.py" record "$T/verdict" "$3"; }
record order red "$broken"; record order green "$base"
[ "$(field order first_red)" = "$broken" ] && ok "a green run on an older commit does not clear a later red" || bad "older green cleared the red"
record order green "$broken"
[ -z "$(field order first_red)" ] && ok "a green run on main clears it" || bad "the red stays after a green run"
record order red "$base"
[ -z "$(field order first_red)" ] && ok "a red run on an older commit does not bring it back" || bad "older red came back"
record order red "$broken"
[ -z "$(field order first_red)" ] && ok "red and green on the same commit is flaky, not known red" || bad "a flaky gate became known red"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
