#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
MAX_RATIO=${HALTPOLL_MAX_RATIO:-0.95}
RUNS=${HALTPOLL_RUNS:-7}
CP_RUNS=${HALTPOLL_CP_RUNS:-5}
MIN_MS=${HALTPOLL_MIN_MS:-500}
NEW_WORDS=${HALTPOLL_WORDS:-}
TESTS="vfork_exit_wait thread_create_join"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

bash tools/build-kernel.sh "$W/k.mb" --stufe 0 > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; exit 1; }

SPEED_SMP=4 SPEED_MIN_MS="$MIN_MS" bash tools/speedcmp/abwords.sh \
    "$W/k.mb" nohaltpoll "$W/k.mb" "$NEW_WORDS" "$W/ab" "${TESTS// /,}" "$RUNS" > "$W/ab.log" 2>&1
ab_rc=$?
if [ "$ab_rc" != 0 ]; then
    tail -10 "$W/ab.log"
    bad "abwords exited with rc=$ab_rc"
fi
for t in $TESTS; do
    line=$(awk -v t="$t" '$1 == t { print }' "$W/ab.log")
    ratio=$(awk -v t="$t" '$1 == t { print $NF }' "$W/ab.log")
    [ -n "$line" ] && printf '  INFO  %s\n' "$line"
    if [ -n "$ratio" ] && awk -v r="$ratio" -v m="$MAX_RATIO" 'BEGIN { exit !(r < m) }'; then
        ok "$t: halt polling $ratio x of nohaltpoll (limit $MAX_RATIO)"
    else
        bad "$t: halt polling ${ratio:-no data} x of nohaltpoll (limit $MAX_RATIO)"
    fi
done

if [ -z "$NEW_WORDS" ]; then
    SPEED_SMP=4 SPEED_MIN_MS="$MIN_MS" bash tools/speedcmp/abwords.sh \
        "$W/k.mb" nohaltpoll "$W/k.mb" nohaltpoll "$W/cp" "${TESTS// /,}" "$CP_RUNS" > "$W/cp.log" 2>&1
    cp_rc=$?
    if [ "$cp_rc" != 0 ]; then
        tail -10 "$W/cp.log"
        bad "counter-proof abwords exited with rc=$cp_rc"
    fi
    for t in $TESTS; do
        line=$(awk -v t="$t" '$1 == t { print }' "$W/cp.log")
        ratio=$(awk -v t="$t" '$1 == t { print $NF }' "$W/cp.log")
        [ -n "$line" ] && printf '  INFO  cp %s\n' "$line"
        if [ -n "$ratio" ] && awk -v r="$ratio" -v m="$MAX_RATIO" 'BEGIN { exit !(r >= m) }'; then
            ok "counter-proof $t: nohaltpoll vs nohaltpoll $ratio x (>= $MAX_RATIO)"
        else
            bad "counter-proof $t: nohaltpoll vs nohaltpoll ${ratio:-no data} x (expected >= $MAX_RATIO)"
        fi
    done
fi

printf 'HALTPOLL: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
