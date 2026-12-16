#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/scantable.sh -- gate for the scan table of lib/wlan/connect.fi: with a full table a stronger network
# replaces the weakest entry (the user's own network must not fall off the list), a weaker one is refused.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== scantable: full scan table =="
python3 -I tools/wlan/scantable_ref.py "$D/in.txt" "$D/exp.txt" || { bad "input builder"; echo "RESULT pass=$pass fail=$fail"; exit 1; }
if ! $FIRNC tools/wlan/scanfmt.fi -o "$D/sf" 2> "$D/err"; then bad "scanfmt.fi build"; head -10 "$D/err"; echo "RESULT pass=$pass fail=$fail"; exit 1; fi
run_case() { # lib dir, output file
    local m="$1"
    if [ "$m" != lib ]; then FIRNLIB="$m" $FIRNC tools/wlan/scanfmt.fi -o "$D/msf" 2> /dev/null || return 1; "$D/msf" < "$D/in.txt" > "$2"
    else "$D/sf" < "$D/in.txt" > "$2"; fi
}
run_case lib "$D/out.txt"
if cmp -s "$D/out.txt" "$D/exp.txt"; then ok "full table: 22 networks -> the 16 strongest incl. HoloG, weakest refused"; else bad "table content"; diff "$D/out.txt" "$D/exp.txt" | head -6; fi
grep -q '^HoloG ' "$D/out.txt" && ok "own network HoloG is listed" || bad "HoloG missing"
[ "$(wc -c < "$D/out.txt")" -le 1024 ] && ok "16 lines fit the /proc/wlan scan text ($(wc -c < "$D/out.txt") <= 1024 octets)" || bad "scan text over 1024 octets"
# counter-probe: the old "full table refuses everything" behaviour must fail the gate
rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib/. "$D/m/"
sed -i 's/if weakest < 0 || rssi <= (\*s).rssi\[weakest as usize\] {/if true {/' "$D/m/wlan/connect.fi"
if cmp -s lib/wlan/connect.fi "$D/m/wlan/connect.fi"; then bad "mutant did not change source"
elif run_case "$D/m" "$D/mut.txt" && ! cmp -s "$D/mut.txt" "$D/exp.txt"; then ok "mutant caught: full table refuses a stronger network"; else bad "mutant NOT caught"; fi
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
