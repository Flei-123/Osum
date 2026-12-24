#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/startlogo/run.sh -- THE START-BUTTON MARK IS DRAWN FROM VECTOR AT THE REAL SIZE.
#
#   bash tools/startlogo/run.sh
#   SL_CAPTURE=<dir> bash tools/startlogo/run.sh     measure existing captures (counter-proof: old tree)
#
# Bug (Surface 2496x1664, scale 3): the mark was a pre-rasterised 16..64 px bitmap, pixel-replicated
# by an integer factor (24 px x 3), so its edges showed 3 px stair blocks and the mark was 72 px in a
# 92 px button.  Fix: taskbar/tbstartlogo.fi renders the SVG at the exact edge (cached).
#
# Per capture (tools/startlogo/capture.sh: scale 1, 2, 3 and a 60 px bar):
#   * size   : `taskbar: mark n=` == min(button h, w) - 4, capped at 128 (blit buffer of tbstartlogo.fi)
#   * sharp  : measure.py compares the crop with an ideal 8x8-supersampled vector render:
#              band_mae (error on the antialiased edge band) <= GATE_BAND, hard <= GATE_HARD
#   * source : tbstartlogo.fi embeds assets/brand/mark.svg, and signet-1024.png (boot picture) is its render (source.py)
#   * counter-proof 1: the same crop reduced 3-fold and pixel-replicated (--block 3) must exceed GATE_BAND
#   * counter-proof 2: SL_CAPTURE=<captures of the old tree> must be red (size and band_mae)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin STARTLOGO
TMPD=$(mktemp -d)
trap 'summary_guard; rm -rf "$TMPD"; summary_exit_status || exit 1' EXIT
GATE_BAND=${SL_GATE_BAND:-10}
GATE_HARD=${SL_GATE_HARD:-0.10}
MAX_EDGE=128
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
field() { sed -E "s/.*$2=([0-9.]+).*/\1/" <<<"$1"; }

# The bar re-lays out while pins appear, so the serial holds several mark positions; the one that was
# on screen when the picture was taken is the one with the lowest edge error.
pick_mark() {  # ppm serial geom
    local line best="" best_band=999999 m b
    while read -r line; do
        m=$(python3 -I tools/startlogo/measure.py "$1" $(( $(field "$3" x) + $(field "$line" x) )) \
            $(( $(field "$3" y) + $(field "$line" y) )) "$(field "$line" n)")
        b=$(field "$m" band_mae)
        awk -v b="$b" -v c="$best_band" 'BEGIN{exit !(b<c)}' && { best=$line; best_band=$b; }
    done < <(grep -a 'taskbar: mark n=' "$2" | sort -u)
    echo "$best"
}

python3 -I tools/startlogo/source.py && ok "start button and boot picture come from assets/brand/mark.svg" || bad "a copy of the mark differs from assets/brand/mark.svg"
python3 -I tools/startlogo/source.py --selftest && ok "counter-proof: a changed copy is rejected" || bad "counter-proof: a changed copy was accepted"

CAP=${SL_CAPTURE:-$TMPD/cap}
if [ -z "${SL_CAPTURE:-}" ]; then
    bash tools/startlogo/capture.sh "$CAP" > "$TMPD/capture.log" 2>&1 || { echo "capture failed"; tail -5 "$TMPD/capture.log"; summary_emit 0 1 0; exit 1; }
    [ -n "${SL_KEEP:-}" ] && { mkdir -p "$SL_KEEP"; cp -r "$CAP"/. "$SL_KEEP"/; }
fi

for run in $(ls -d "$CAP"/*/ | xargs -n1 basename); do
    s=$CAP/$run/serial.txt
    [ -s "$s" ] || { bad "$run: no serial"; continue; }
    geom=$(grep -a 'taskbar: geom' "$s" | tail -1)
    start=$(grep -a 'taskbar: start x=' "$s" | tail -1)
    mark=$(pick_mark "$CAP/$run/00-desktop.ppm" "$s" "$geom")
    [ -n "$mark" ] || { bad "$run: no mark line"; continue; }
    n=$(field "$mark" n); mx=$(field "$mark" x); my=$(field "$mark" y)
    gx=$(field "$geom" x); gy=$(field "$geom" y)
    sw=$(field "$start" w); sh=$(field "$start" h)
    want=$(( (sh < sw ? sh : sw) - 4 )); [ $want -gt $MAX_EDGE ] && want=$MAX_EDGE
    [ "$n" -eq "$want" ] && ok "$run size n=$n" || bad "$run size n=$n, want $want"
    m=$(python3 -I tools/startlogo/measure.py "$CAP/$run/00-desktop.ppm" $((gx + mx)) $((gy + my)) "$n")
    band=$(field "$m" band_mae); hard=$(field "$m" hard)
    echo "  $run [$m]"
    awk -v b="$band" -v g="$GATE_BAND" 'BEGIN{exit !(b<=g)}' && ok "$run band_mae $band <= $GATE_BAND" || bad "$run band_mae $band > $GATE_BAND"
    awk -v h="$hard" -v g="$GATE_HARD" 'BEGIN{exit !(h<=g)}' && ok "$run hard $hard <= $GATE_HARD" || bad "$run hard $hard > $GATE_HARD"
    c=$(python3 -I tools/startlogo/measure.py "$CAP/$run/00-desktop.ppm" $((gx + mx)) $((gy + my)) "$n" --block 3)
    cb=$(field "$c" band_mae)
    echo "  $run block3 [$c]"
    awk -v b="$cb" -v g="$GATE_BAND" 'BEGIN{exit !(b>g)}' && ok "$run counter-proof (block 3) is red: band_mae $cb" || bad "$run counter-proof (block 3) not red: band_mae $cb"
done
# Floor 6 = both source checks and one capture run with all four checks (SL_CAPTURE may point at a single run).
summary_emit "$pass" "$fail" 6
