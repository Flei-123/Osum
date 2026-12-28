#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `ring3entry`: no way into ring 3 runs on the user's stack with interrupts on (double fault on the Surface).
# The race window is a few instructions wide, 45 s of process starts in QEMU did not hit it, so the source is checked.
set -uo pipefail
cd "$(dirname "$0")/../.."
SOURCES="kernel/arch/x86_64/switch.s kernel/arch/x86_64/isr.s"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

python3 -I tools/ring3entry/check.py $SOURCES > "$T/out" && ok "interrupts are off before the user stack is loaded" || bad "a routine enters ring 3 with interrupts on"
sed 's/^/        /' "$T/out"
for routine in enter_user_task enter_user; do
    grep -q "^ok  $routine " "$T/out" && ok "$routine is covered" || bad "$routine is not covered"
done
for source in $SOURCES; do
    planted="$T/$(basename "$source")"
    sed '/^ *cli\b/d' "$source" > "$planted"
    python3 -I tools/ring3entry/check.py "$planted" > /dev/null && bad "counter-proof: $source without cli passes" || ok "counter-proof: $source without cli is refused"
done
echo "RING3ENTRY: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
