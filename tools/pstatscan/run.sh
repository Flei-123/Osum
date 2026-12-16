#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pstatscan/run.sh -- every task-table scan covers all 512 slots (ratchet baseline + counter-proofs).
# Counter-proof on the real old code: PSTATSCAN_OLD_REF (default 3a53ebf10) still has `ota boot` scanning 32 slots.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin PSTATSCAN
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "  OK    $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $1"; }

work="$(mktemp -d)"
trap 'summary_guard; rm -rf "$work"' EXIT
lint="python3 -I tools/pstatscan/lint.py"

if $lint . tools/pstatscan/baseline.txt > "$work/real.log" 2> "$work/real.err"; then
    ok "no task-table scan outside the baseline stops before slot 512 ($(wc -l < "$work/real.log") baselined files)"
else
    bad "task-table scans are outside the baseline"
    head -10 "$work/real.err"
fi

: > "$work/empty.txt"
mkdir -p "$work/mut/kernel/user"
git -C "$work/mut" init -q
probe() { # name bound
    printf 'fn find() {\n    var i: u64 = 0\n    while i < %s {\n        let st: u64 = ulib.sys(ulib.SYS_PSTAT, i, ulib.P_STATE, 0)\n        i = i + 1\n    }\n}\n' "$2" > "$work/mut/kernel/user/$1.fi"
    git -C "$work/mut" add -A
}
probe short 32
if $lint "$work/mut" "$work/empty.txt" > /dev/null 2>&1; then
    bad "counter-proof: a scan of 32 slots was not caught"
else
    ok "counter-proof: a scan of 32 slots is caught"
fi
rm -f "$work/mut/kernel/user/short.fi"
probe full 512
if $lint "$work/mut" "$work/empty.txt" > /dev/null 2>&1; then
    ok "control: a scan of 512 slots passes"
else
    bad "control: a scan of 512 slots was flagged"
fi

# The code before the fix: `ota boot` could not see a taskbar in slot 32 or higher.
rm -f "$work/mut/kernel/user/full.fi"
mkdir -p "$work/mut/kernel/user/ota"
if git show "${PSTATSCAN_OLD_REF:-3a53ebf10}:kernel/user/ota/otacmd.fi" > "$work/mut/kernel/user/ota/otacmd.fi" 2> /dev/null; then
    git -C "$work/mut" add -A
    if $lint "$work/mut" "$work/empty.txt" > /dev/null 2>&1; then
        bad "counter-proof: the old otacmd.fi (scan of 32 slots) was not caught"
    else
        ok "counter-proof: the old otacmd.fi (scan of 32 slots) is caught"
    fi
else
    bad "counter-proof: cannot read otacmd.fi at ${PSTATSCAN_OLD_REF:-3a53ebf10}"
fi

summary_emit "$pass" "$fail" 4
