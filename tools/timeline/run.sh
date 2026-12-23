#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/timeline/run.sh -- host gate of the timeline prototypes (docs/TIMELINE.md): restartable jump and exact WASM rewind.
set -uo pipefail
cd "$(dirname "$0")"
. ../lib/summary.sh
SUMMARY_PREFIX=TIMELINE
WASM_APP=${WASM_APP:-/root/firn/demos/webapp/notebook.wasm}
FONT=${FONT:-/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

echo "== 1. a jump killed at every step, torn appends, a flipped bit =="
mkdir "$T/crash"
if node crash_test.mjs "$T/crash" > "$T/crash.out" 2>&1; then
    n=$(grep -c '^ok' "$T/crash.out")
    [ "$n" = 3 ] && ok "crash_test.mjs: 3 of 3 checks" || bad "crash_test.mjs: only $n of 3 checks ran"
else
    bad "crash_test.mjs"; tail -15 "$T/crash.out"
fi

echo "== 2. a WASM app repeats its frames after a jump =="
if [ ! -f "$WASM_APP" ] || [ ! -f "$FONT" ]; then
    bad "missing $WASM_APP or $FONT (set WASM_APP / FONT)"
elif node wasm_bench.mjs "$WASM_APP" "--font=$FONT" > "$T/wasm.out" 2>&1 && grep -q 'frames equal$' "$T/wasm.out"; then
    ok "$(tail -1 "$T/wasm.out")"
else
    bad "wasm_bench.mjs"; tail -15 "$T/wasm.out"
fi

summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
