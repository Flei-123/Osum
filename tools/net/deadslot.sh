#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/net/deadslot.sh -- gate against TCP slots that outlive their socket: host build of tools/net/deadslot.fi, plus
# counter-check builds with each half of the release path removed that must fail.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
mutant() {
    local name=$1 script=$2
    rm -rf "$D/m" "$D/mm"; mkdir -p "$D/m"; cp -r lib/. "$D/m/"
    sed -i "$script" "$D/m/net/tcp.fi"
    cmp -s lib/net/tcp.fi "$D/m/net/tcp.fi" && { bad "mutant '$name' changed nothing"; return; }
    if FIRNLIB="$D/m" $FIRNC tools/net/deadslot.fi -o "$D/mm" 2> "$D/err" && ! "$D/mm" > /dev/null 2>&1; then
        ok "mutant caught: $name"; else bad "mutant NOT caught: $name"; fi
}
echo "== deadslot: a released TCP handle gives its slot back =="
if $FIRNC tools/net/deadslot.fi -o "$D/ds" 2> "$D/err"; then ok "tools/net/deadslot.fi builds"; else bad "build"; head -20 "$D/err"; fi
if [ -x "$D/ds" ] && "$D/ds" > "$D/out"; then ok "200 dead connections leave no slot behind"; else bad "slots leak (exit $?)"; fi
mutant "release keeps a dead slot" 's/    if (\*c).state == S_CLOSED {/    if false {/'
mutant "a reset after release keeps the slot" 's/ || (\*c).released == 1 {/ {/'
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
