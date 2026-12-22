#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/bisect-gate-test.sh -- self-test of bisect-gate.sh with the real gates.sh on a throwaway repo.
set -uo pipefail
QA=$(cd "$(dirname "$0")" && pwd)
. "$QA/../lib/summary.sh"
summary_begin QABISECT
T=$(mktemp -d); trap 'rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
export GATES_HEAVY=$T/no-heavy GATES_TIMES=$T/times.tsv GATES_LASTGREEN=$T/lastgreen.tsv
export OSUM_REPO=$T/repo

git init -q "$OSUM_REPO"
cd "$OSUM_REPO" || exit 1
mkdir -p tools/english tools/demo
printf 'import sys\nsys.exit(0)\n' > tools/english/count.py
commit() { # message, body of the demo gate
    printf '#!/usr/bin/env bash\n%s\n' "$2" > tools/demo/run.sh
    git add -A && git commit -qm "$1" --allow-empty && git rev-parse HEAD
}
RED='echo "  FAIL  demo broke"; exit 1'
good=$(commit c1 'exit 0')
commit c2 'exit 0 # still fine' >/dev/null
breaker=$(commit "c3 breaks demo" "$RED")
commit c4 "$RED # later" >/dev/null
head_red=$(commit c5 "$RED # latest")

verdict() { # name, expected text, good, bad
    local out
    out=$(bash "$QA/bisect-gate.sh" demo "$3" "$4" 2>&1)
    [[ $out == *"$2"* ]] && ok "$1" || bad "$1: got '$out'"
}
verdict "a lasting red is traced to the commit that broke it" \
    "first bad commit: $(git log -1 --format=%h "$breaker") c3 breaks demo" "$good" "$head_red"
verdict "a red that does not repeat blames nobody" "not reproducible" "$good" "$good"
verdict "a red on the last green commit too blames nobody" "no code cause" "$breaker" "$head_red"
GATES_RED_LOGS=$T/red GATES_RESULTS=$T/results bash "$QA/gates.sh" --root "$OSUM_REPO" --changed --only demo --run \
    --counter off --base HEAD > /dev/null 2>&1
grep -q "demo broke" "$T/red/demo.log" 2>/dev/null && ok "the log of a red gate is kept" || bad "no log of the red gate"
skipped=$(commit c6 'exit 125')
verdict "a skipped gate is inconclusive" "inconclusive" "$good" "$skipped"

summary_emit "$pass" "$fail" 5
