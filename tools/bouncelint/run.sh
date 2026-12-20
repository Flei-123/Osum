#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: the shared socket bounce page is only used under mmlock.scratch_lock (see lint.py).
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "OK   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if python3 -I tools/bouncelint/lint.py . > "$work/real.log"; then
    ok "all bounce page users hold the scratch lock ($(tail -1 "$work/real.log"))"
else
    bad "unlocked bounce page user"
    tail -5 "$work/real.log"
fi

mkdir -p "$work/mut/kernel/probe"
git -C "$work/mut" init -q
printf 'fn recv(state: u64) {\n    let b: u64 = inet.bounce(state)\n    copy_out(b)\n}\n' > "$work/mut/kernel/probe/a.fi"
git -C "$work/mut" add -A
if python3 -I tools/bouncelint/lint.py "$work/mut" > /dev/null; then
    bad "counter-proof: unlocked bounce use was not caught"
else
    ok "counter-proof: unlocked bounce use is caught"
fi

printf 'fn recv(state: u64) {\n    let fl: u64 = mmlock.scratch_lock(state)\n    let b: u64 = inet.bounce(state)\n    mmlock.scratch_unlock(state, fl)\n}\n' > "$work/mut/kernel/probe/a.fi"
if python3 -I tools/bouncelint/lint.py "$work/mut" > /dev/null; then
    ok "control: locked bounce use passes"
else
    bad "control: locked bounce use was flagged"
fi

echo "bouncelint: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
