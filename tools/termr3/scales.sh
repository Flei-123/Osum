#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Title-bar tabs and zoom at 150 % (EDID size of a 1920x1080 panel of 293x165 mm) and 200 % interface scale: the strip
# follows the server's title bar height (dump line `term: strip`), the grid shrinks with the scale and a zoom step still
# changes it. Pictures: SCALES_OUT=<dir> keeps them (s0-zoomed, s1-two-tabs per scale) for a look.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin TERMSCALES
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
export DESIGNBUILD="$TMPD/build"
: > "$TMPD/flag"
MIN_STRIP_150=45   # 33 px at 100 % times 1.5, rounded down generously
MIN_STRIP_200=60
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
run_scale() { # <name> <min strip h> [machine args...]
    local name=$1 min=$2; shift 2
    bash tools/design/eh6.sh "$TMPD/$name" accel=kvm tafel=nein moreprogs=term "xfile=/etc/termdump=$TMPD/flag" \
        drehbuch=tools/termr3/scales.txt "$@" > "$TMPD/$name.log" 2>&1
    local s="$TMPD/$name/serial.txt"
    local line; line=$(grep -a "term: strip on=1" "$s" | tail -1)
    local h; h=$(printf '%s' "$line" | sed -n 's/.* h=\([0-9]*\) oy=.*/\1/p')
    local oy; oy=$(printf '%s' "$line" | sed -n 's/.* oy=\([0-9]*\) .*/\1/p')
    if [ -n "$h" ] && [ "$h" -ge "$min" ] && [ "$oy" = "$h" ]; then ok "$name: strip in the title bar, $h px high, text area starts at $oy (>= $min)"; else bad "$name: strip line '$line' (want h >= $min and oy == h)"; fi
    local z; z=$(grep -a "term: zoom pct=" "$s" | sed -n 's/.*pct=\([0-9]*\) .*/\1/p' | sort -u | tr '\n' ' ')
    case " $z" in *" 114 "*) ok "$name: Ctrl+Plus took one step (pct seen: $z)" ;; *) bad "$name: no 114 % step in the dump (pct seen: $z)" ;; esac
    local tabs; tabs=$(grep -a "term: tabs 2" "$s" | head -1)
    [ -n "$tabs" ] && ok "$name: second tab opened" || bad "$name: second tab missing"
    if [ -n "${SCALES_OUT:-}" ]; then
        mkdir -p "$SCALES_OUT"
        for n in "$TMPD/$name"/s*.ppm; do python3 tools/design/ppm2png.py "$n" "$SCALES_OUT/$name-$(basename "$n" .ppm).png" > /dev/null 2>&1; done
    fi
}
run_scale scale150 "$MIN_STRIP_150" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)"
run_scale scale200 "$MIN_STRIP_200" uiscale=2
summary_emit "$pass" "$fail" 6
summary_exit_status
