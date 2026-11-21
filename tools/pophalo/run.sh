#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${POPHALO_OUT:-$(mktemp -d)}
[ -n "${POPHALO_OUT:-}" ] || trap 'rm -rf "$OUT"' EXIT
[ -n "${POPHALO_REUSE:-}" ] || bash tools/pophalo/shots.sh "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
GATE_EXTENT=${POPHALO_GATE_EXTENT:-2}
COUNTER_EXTENT=${POPHALO_COUNTER_EXTENT:-8}
field() { sed -E "s/.*$2=([0-9]+).*/\1/" <<<"$1"; }
extent() {
    local ex=$1 ey=$2 ew=$3 eh=$4 bx=$5 by=$6 bw=$7 bh=$8 m=0 d
    for d in $((ex - bx)) $((ey - by)) $((bx + bw - ex - ew)) $((by + bh - ey - eh)); do
        [ "$d" -lt 0 ] && d=$((-d))
        [ "$d" -gt "$m" ] && m=$d
    done
    echo "$m"
}
box_of() { sed -E 's/.*box=([0-9]+),([0-9]+),([0-9]+),([0-9]+) .*/\1 \2 \3 \4/' <<<"$1" | awk '{print $1, $2, $3 - $1, $4 - $2}'; }
for r in s1l s1d s2l s2d; do
    sc=${r:1:1}
    S="$OUT/$r/serial.txt"
    bar_rect=$(grep -a -m1 'taskbar: context empty x=' "$S" | sed -E 's/.* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+).*/\1 \2 \3 \4/')
    for n in 03-calendar 04-quick-settings 05-start-menu 06-tooltip; do
        [ -f "$OUT/$r/$n.ppm" ] || { bad "$r $n: no picture"; continue; }
        line=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc")
        printf '  INFO  %s %s: %s\n' "$r" "$n" "$line"
    done
    for pair in "01-bar-menu:$bar_rect"; do
        n=${pair%%:*}; rect=${pair#*:}
        [ -n "$rect" ] || { bad "$r $n: no menu rectangle in the serial log"; continue; }
        line=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc")
        e=$(extent $rect $(box_of "$line"))
        [ "$e" -le "$GATE_EXTENT" ] && ok "$r $n: picture ends at the menu edge (extent $e px)" || bad "$r $n: picture reaches $e px beyond the menu (plate)"
        if [ "$n" = 01-bar-menu ]; then
            cline=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc" --plate)
            e=$(extent $rect $(box_of "$cline"))
            [ "$e" -ge "$COUNTER_EXTENT" ] && ok "$r counter-proof: a painted plate is seen (extent $e px)" || bad "$r counter-proof: painted plate not seen (extent $e px)"
        fi
    done
done
echo "POPHALO: $pass passed, $fail failed"
[ "$fail" = 0 ]
