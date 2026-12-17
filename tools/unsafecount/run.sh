#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "OK   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if python3 -I tools/unsafecount/ratchet.py > "$work/real.log"; then
    ok "unsafe numbers within baseline ($(head -1 "$work/real.log"))"
else
    bad "unsafe numbers exceed baseline"
    grep '^FAIL' "$work/real.log" | head -5
fi

# Counter-proofs run on a throwaway repo against the real baseline.
mut="$work/mut"
mkdir -p "$mut/kernel/probe"
git -C "$mut" init -q
printf 'profile kernel\nfn f() {\n    // asm("nop")\n    let s: [u8; 9] = "asm(nop)\\0"\n}\n' > "$mut/kernel/probe/a.fi"
git -C "$mut" add -A
if python3 -I tools/unsafecount/ratchet.py --root "$mut" > /dev/null; then
    ok "control: asm in comment and string is not counted"
else
    bad "control: comment/string asm was counted"
fi

printf 'profile kernel\nfn f() {\n    asm("nop")\n}\n' > "$mut/kernel/probe/a.fi"
git -C "$mut" add -A
if python3 -I tools/unsafecount/ratchet.py --root "$mut" > /dev/null; then
    bad "counter-proof: a new asm in a new file was not caught"
else
    ok "counter-proof: a new asm in a new file is caught"
fi

printf 'profile kernel\nfn f(a: u64) {\n    poke(a, 1)\n}\n' > "$mut/kernel/probe/a.fi"
git -C "$mut" add -A
if python3 -I tools/unsafecount/ratchet.py --root "$mut" > /dev/null; then
    bad "counter-proof: a new raw pointer site was not caught"
else
    ok "counter-proof: a new raw pointer site is caught"
fi

echo "unsafecount: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
