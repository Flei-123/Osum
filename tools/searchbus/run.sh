#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU gate of the bus search provider (docs/SEARCH-PROVIDERS.md section 2): the start menu asks the test provider
# `searchdemo` over the action bus, starts it on demand and survives every kind of bad answer.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# One bundle for the provider; the second run declares nothing (counter-proof: no declaration, no provider).
make_apps() { # make_apps <dir> <search line>
    mkdir -p "$1"
    cp -a assets/apps/trashbin.osp "$1/sdemo.osp"
    sed -i -e 's|^name=.*|name=Search demo|' -e 's|^info=.*|info=Test provider|' -e 's|^keys=.*|keys=sdemotool|' \
        -e 's|^id=.*|id=com.test.sdemo|' "$1/sdemo.osp/INFO"
    [ -n "$2" ] && sed -i "/^name=/a $2" "$1/sdemo.osp/INFO"
    printf '/bin/searchdemo\n' > "$1/sdemo.osp/start.txt"
    for keep in explorer settings; do cp -a assets/apps/$keep.osp "$1/"; done
}
make_apps "$TMPD/apps-real" "search=bus:sdemo"
make_apps "$TMPD/apps-none" ""

run_case() { # run_case <name> <apps dir>
    APPS_DIR="$2" EH_MKFS_EXTRA="/etc/actions.d/sdemo.actions=$ROOT/tools/searchbus/sdemo.actions@0644" \
        DESIGNBUILD="$TMPD/build-$1" bash tools/design/eh6.sh "$TMPD/$1" res=1280x800 accel=kvm tafel=nein \
        moreprogs="orientbus searchdemo" drehbuch="$ROOT/tools/searchbus/script.txt" > "$TMPD/$1.log" 2>&1
}
echo "== two runs in parallel: provider declared, provider not declared =="
run_case real "$TMPD/apps-real" &
P1=$!
run_case none "$TMPD/apps-none" &
P2=$!
wait $P1 $P2

S="$TMPD/real/serial.txt"
[ -n "${SEARCHBUS_KEEP:-}" ] && { mkdir -p "$SEARCHBUS_KEEP"; cp "$TMPD/real/serial.txt" "$SEARCHBUS_KEEP/serial.txt" 2>/dev/null; }
N="$TMPD/none/serial.txt"
[ -s "$S" ] || { bad "no serial output: $(tail -3 "$TMPD/real.log" | tr '\n' ' ')"; echo "SEARCHBUS: $pass passed, $fail failed"; exit 1; }

# the log lines of one typed term: from its first summary to the first line of another term
seg() { awk -v t="launcher: search [$2]" 'index($0, t) { p = 1; print; next } /launcher: search \[/ { if (p) exit } p' "$1"; }
rows_of() { seg "$S" "$1" | sed -n 's/.*bus provider \[sdemo\] rows=\([0-9]*\).*/\1/p' | tail -1; }
treffer_of() { seg "$S" "$1" | grep -a 'treffer=' | sed -n "s/.*treffer=\([0-9]*\).*/\1/p"; }

grep -aq 'searchdemo: serving a.sdemo' "$S" && ok "the launcher started the provider on demand (err app_not_running -> spawn -> retry)" \
    || bad "the provider was never started"
[ "$(rows_of kiwi)" = 2 ] && ok "kiwi: two bus rows arrived" || bad "kiwi: rows=$(rows_of kiwi)"
seg "$S" kiwi | grep -aq 'Kiwi one' && ok "kiwi: the row title is in the list" || bad "kiwi: 'Kiwi one' is not in the list"
[ "$(rows_of ghost)" = 1 ] && ok "ghost: the id metas does not know is dropped (1 of 2 rows)" || bad "ghost: rows=$(rows_of ghost), expected 1"
seg "$S" boom | grep -aq 'bus provider \[sdemo\] failed' && ok "boom: an error reply drops only that provider" || bad "boom: no 'failed' line"
seg "$S" boom | grep -aq 'treffer=' && ok "boom: the list itself still builds" || bad "boom: no list"
seg "$S" hang | grep -aq 'bus provider \[sdemo\] slow ms=150' && ok "hang: marked slow after 150 ms" || bad "hang: no slow line"
seg "$S" hang | grep -aq 'bus provider \[sdemo\] failed' && ok "hang: given up after the hard stop, no rows" || bad "hang: never given up"
seg "$S" slow | grep -aq 'bus provider \[sdemo\] slow ms=150' && ok "slow: marked slow" || bad "slow: no slow line"
[ "$(rows_of slow)" = 2 ] && ok "slow: the late rows still arrived" || bad "slow: rows=$(rows_of slow)"
first=$(treffer_of slow | head -1); last=$(treffer_of slow | tail -1)
[ -n "$first" ] && [ -n "$last" ] && [ "$last" -gt "$first" ] && ok "slow: the late rows were appended to the open list ($first -> $last hits)" \
    || bad "slow: list did not grow ($first -> $last)"
grep -aq 'launcher: bus activate \[sdemo\] result=1 .*err bad_arg' "$S" && ok "gone: Enter called activate and the provider refused it" || bad "gone: no refused activate in the log"
awk '/launcher: bus activate \[sdemo\] result=1/ {p=1; next} p && /launcher: search \[/ {exit} p && /launcher: zugemacht/ {found=1} END {exit !found}' "$S" \
    && bad "gone: the menu closed although activate failed" || ok "gone: a refused activate keeps the menu open"
grep -aq 'searchdemo: activate a1' "$S" && ok "kiwi: Enter on the top bus row activated id a1" || bad "kiwi: a1 was not activated"
awk '/searchdemo: activate a1/ {p=1; next} p && /launcher: zugemacht/ {found=1} END {exit !found}' "$S" \
    && ok "kiwi: the menu closed after a successful activate" || bad "kiwi: the menu stayed open"
grep -aq 'launcher: .*[Pp]anic\|#PF\|program died\|desk: shell launcher ended' "$S" && bad "the launcher died during the run" || ok "the launcher survived every bad answer"
# counter-proof: no search=bus: line in INFO means the launcher never talks to the provider
if [ -s "$N" ]; then
    grep -aq 'bus provider \[' "$N" && bad "undeclared provider was asked anyway" || ok "counter-proof: without 'search=bus:' no provider is asked"
    grep -aq 'searchdemo: serving' "$N" && bad "undeclared provider was started" || ok "counter-proof: without the declaration the provider is not started"
else
    bad "counter-proof run has no serial output"
fi
echo "SEARCHBUS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
