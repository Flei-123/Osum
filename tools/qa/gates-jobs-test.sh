#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/gates-jobs-test.sh -- gates.sh --jobs N runs at most N gates at once, red ones included;
# times.tsv records the run time without the wait in the queue.
set -uo pipefail
QA=$(cd "$(dirname "$0")" && pwd)
. "$QA/../lib/summary.sh"
summary_begin QAJOBS
T=$(mktemp -d); trap 'rm -rf "$T"; summary_guard' EXIT
LIMIT=2; GATE_COUNT=8
export GATES_HEAVY=$T/no-heavy GATES_TIMES=$T/times.tsv GATES_LASTGREEN=$T/lastgreen.tsv

git init -q "$T/repo"
cd "$T/repo" || exit 1
mkdir -p tools/english "$T/running"
printf 'import sys\nsys.exit(0)\n' > tools/english/count.py
names=()
for i in $(seq "$GATE_COUNT"); do
    mkdir -p "tools/g$i"
    # every second gate fails: a failing neighbour must not lift the limit either
    printf 'touch "%s/%s"; ls "%s" | wc -l >> "%s/seen"; sleep 1; rm "%s/%s"; exit %s\n' \
        "$T/running" "$i" "$T/running" "$T" "$T/running" "$i" $((i % 2)) > "tools/g$i/run.sh"
    names+=("g$i")
done
git add -A && git commit -qm gates
bash "$QA/gates.sh" --root "$T/repo" --changed --only "$(IFS=,; echo "${names[*]}")" --run --jobs "$LIMIT" \
    --counter off --base HEAD > "$T/log" 2>&1
pass=0; fail=0
peak=$(sort -n "$T/seen" | tail -1)
started=$(wc -l < "$T/seen")
if [[ $started -eq $GATE_COUNT && $peak -le $LIMIT ]]; then
    echo "  OK    $started gates ran, at most $peak at once (limit $LIMIT)"
    pass=1
else
    echo "  FAIL  $started of $GATE_COUNT gates ran, $peak at once (limit $LIMIT)"
    fail=1
fi
# the queue of heavy must not count as run time of the gate
QUEUE=3
printf '#!/bin/sh\nsleep %s\nexec "$@"\n' "$QUEUE" > "$T/queueing-heavy" && chmod +x "$T/queueing-heavy"
GATES_HEAVY=$T/queueing-heavy GATES_TIMES=$T/queued.tsv bash "$QA/gates.sh" --root "$T/repo" --changed --only g2 --run \
    --counter off --base HEAD > "$T/queued.log" 2>&1
read -r ran wait_s < <(awk -F'\t' '{sub("wait=", "", $5); print $2, $5}' "$T/queued.tsv")
if (( ${ran:-99} < QUEUE && ${wait_s:-0} >= QUEUE - 1 )); then
    echo "  OK    run time $ran s and queue wait $wait_s s are recorded apart"
    pass=$((pass + 1))
else
    echo "  FAIL  run time '${ran:-}' s, queue wait '${wait_s:-}' s with a queue of $QUEUE s"
    fail=$((fail + 1))
fi
summary_emit "$pass" "$fail"
