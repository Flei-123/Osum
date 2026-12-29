#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/winhalf/run.sh -- r14 gate: no half-finished window picture on a resize or a focus change.
# Code under test: kernel/ui/wm/wmkeep.fi, kernel/ui/wm/wmcore.fi, kernel/ui/wm/tiling.fi.
#
#   bash tools/winhalf/run.sh        (start it through /root/jarvis/bin/heavy)
#
# /bin/winhalf (kernel/user/winhalf.fi) answers every resize late and reads the screen before it repaints. Counted is every
# sample of its client area that does not show its own colour. Scales 100/150/200 %, light and dark: 0 bad samples.
# Counter-proof: the kernel word `resizeclear` empties the window on a resize, and the same count must be large.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

STEPS="start grow-pending grow-attached grow-painted shrink-pending shrink-attached shrink-painted focus-a focus-b"

run_probe() { # run_probe <name> <mode> <uiscale> <extra word>
    bash tools/alltag/build.sh "$D/$1" kbd=no accel=kvm shot=no uitrace=no res=1920x1200 "uiscale=$3" "mode=$2" \
        "extra=wigapp=/bin/winhalf wighalt=60 $4" "waitfor=^winhalf: done" progs="winhalf sh echo" > "$D/$1.log" 2>&1
}

total_bad() { # total_bad <serial>: bad samples over all steps
    awk '/^winhalf: / && $2 != "done" { n += $3 } END { print n + 0 }' "$1"
}

judge() { # judge <name>: every step ran with samples and none of them was bad
    local s="$D/$1/serial.txt" step line missing="" dirty=""
    grep -a '^winhalf: done' "$s" > /dev/null 2>&1 || { bad "$1: the probe did not finish"; tail -5 "$D/$1.log"; return; }
    for step in $STEPS; do
        line=$(grep -a "^winhalf: $step " "$s")
        echo "$line" | awk '$4 >= 100 { seen = 1 } END { exit !seen }' || missing="$missing $step"
        echo "$line" | awk '$3 > 0 { b = 1 } END { exit !b }' && dirty="$dirty $step($(echo "$line" | awk '{ n += $3 } END { print n }'))"
    done
    [ -z "$missing" ] && ok "$1: all steps were sampled" || bad "$1: steps without samples:$missing"
    [ -z "$dirty" ] && ok "$1: 0 half-finished samples" || bad "$1: half-finished samples in$dirty"
}

for mode in light dark; do
    for scale in 1 1.5 2; do
        run_probe "$mode-$scale" "$mode" "$scale" ""
        judge "$mode-$scale"
        if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; cp "$D/$mode-$scale/serial.txt" "$KEEP/$mode-$scale.txt"; fi
    done
done

run_probe counter light 1 resizeclear
S="$D/counter/serial.txt"
N=$(total_bad "$S" 2>/dev/null)
[ "${N:-0}" -gt 100 ] && ok "counter-proof: resizeclear shows $N half-finished samples" || bad "counter-proof sees only ${N:-0} -- the probe measures nothing"
echo "WINHALF: $pass passed, $fail failed"
[ "$fail" = 0 ]
