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
GATE_SHADOW_MIN=${POPHALO_SHADOW_MIN:-300}
GATE_REACH_MAX_PT=${POPHALO_REACH_MAX_PT:-24}
GATE_REACH_MIN=${POPHALO_REACH_MIN:-3}
shadow_gate() {
    local r=$1 n=$2 line=$3 sc=$4 sh rc sb op
    sh=$(field "$line" shadow); rc=$(field "$line" reach); sb=$(field "$line" sbright); op=$(field "$line" opaque)
    [ "$sh" -ge "$GATE_SHADOW_MIN" ] && ok "$r $n: popup shadow is composed ($sh px)" || bad "$r $n: no popup shadow ($sh px < $GATE_SHADOW_MIN)"
    [ "$rc" -ge "$GATE_REACH_MIN" ] && [ "$rc" -le $((GATE_REACH_MAX_PT * sc)) ] && ok "$r $n: shadow reach $rc px" || bad "$r $n: shadow reach $rc px outside $GATE_REACH_MIN..$((GATE_REACH_MAX_PT * sc))"
    [ "$sb" -le 2 ] && [ "$op" = 0 ] && ok "$r $n: outside the menu only alpha darkening (brighter $sb, opaque $op)" || bad "$r $n: opaque pixels outside the menu (brighter $sb, opaque $op)"
}
shadow_counter() {
    local r=$1 n=$2 sc=$3 cline sb op rc
    cline=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc" --plate)
    sb=$(field "$cline" sbright); op=$(field "$cline" opaque); rc=$(field "$cline" reach)
    if [ "$sb" -gt 2 ] || [ "$op" -gt 0 ] || [ "$rc" -gt $((GATE_REACH_MAX_PT * sc)) ]; then
        ok "$r counter-proof: a painted plate is seen (brighter $sb, opaque $op, reach $rc)"
    else
        bad "$r counter-proof: painted plate not seen (brighter $sb, opaque $op, reach $rc)"
    fi
}
for r in s1l s1d s2l s2d s1n; do
    sc=${r:1:1}
    S="$OUT/$r/serial.txt"
    bar_rect=$(grep -a -m1 'taskbar: context empty x=' "$S" | sed -E 's/.* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+).*/\1 \2 \3 \4/')
    for n in 03-calendar 04-quick-settings 05-start-menu 06-tooltip; do
        [ -f "$OUT/$r/$n.ppm" ] || { bad "$r $n: no picture"; continue; }
        line=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc")
        printf '  INFO  %s %s: %s\n' "$r" "$n" "$line"
    done
    n=01-bar-menu
    [ -n "$bar_rect" ] || { bad "$r $n: no menu rectangle in the serial log"; continue; }
    line=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc")
    printf '  INFO  %s %s: %s\n' "$r" "$n" "$line"
    if [ "$r" = s1n ]; then
        e=$(extent $bar_rect $(box_of "$line"))
        [ "$e" -le "$GATE_EXTENT" ] && ok "$r $n: no shadow, picture ends at the menu edge (extent $e px)" || bad "$r $n: picture reaches $e px beyond the menu (plate)"
        cline=$(python3 -I tools/pophalo/measure.py "$OUT/$r/00-base.ppm" "$OUT/$r/$n.ppm" "$sc" --plate)
        e=$(extent $bar_rect $(box_of "$cline"))
        [ "$e" -ge "$COUNTER_EXTENT" ] && ok "$r counter-proof: a painted plate is seen (extent $e px)" || bad "$r counter-proof: painted plate not seen (extent $e px)"
        continue
    fi
    shadow_gate "$r" "$n" "$line" "$sc"
    shadow_counter "$r" "$n" "$sc"
done
echo "POPHALO: $pass passed, $fail failed"
[ "$fail" = 0 ]
