#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Corner ink gate: the task manager's KPI tiles and process table show no pixel outside their rounded shape (a generic
# plate/ring with a smaller radius under the custom plate used to leave one) at 100 %, 150 % (Surface EDID) and 200 %,
# dark and light, accent d64045 (the Surface's scheme). Counter-proof tree: a tile rim with another radius than the plate.
#   bash tools/cornerink/run.sh [<keep-dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
KEEP=${1:-}
TMPD=$(mktemp -d)
TREES=""
trap 'cd "$ROOT"; for t in $TREES; do git worktree remove --force "$t" > /dev/null 2>&1; done; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ACCENT=d64045
PANEL_PT=8; FIELD_PT=4
# Region inside the task manager's client area; its top-left pixel must be the ground colour next to the first tile row.
# 100 % and 150 %: window at 20,17 (961 px wide); 200 %: the window fills the screen and the navigation is wider.
region_for() { # <scale>
    case "$1" in 2) echo 376,70,1900,1000 ;; *) echo 208,52,976,626 ;; esac
}
printf 'warte 25\nfahre 1800,1000\nwarte 2\nfoto tm\n' > "$TMPD/script.txt"
EDID150="extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)"

run_case() { # <name> <scale> <mode> <tree> <edid arg or ->
    local name=$1 scale=$2 mode=$3 tree=$4 edid=$5 extra="wigapp=/bin/taskmgr"
    [ "$edid" != "-" ] && extra="${edid#extra=} $extra"
    ( cd "$tree" && DESIGNBUILD="$TMPD/$name.build" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$TMPD/$name" \
        accel=kvm tafel=nein res=1920x1080 mode="$mode" accent=$ACCENT uiscale="$scale" "extra=$extra" \
        drehbuch="$TMPD/script.txt" > "$TMPD/$name.log" 2>&1 )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$name"; cp "$TMPD/$name"/*.ppm "$KEEP/$name/" 2>/dev/null; }
}

verdict() { # <name> <scale>  (radius px = design points x scale, rounded like fscore.rtok)
    local ppm="$TMPD/$1/tm.ppm"
    [ -s "$ppm" ] || { echo nopictures; return; }
    local panel field
    panel=$(python3 -I -c "print(round($PANEL_PT*$2))"); field=$(python3 -I -c "print(round($FIELD_PT*$2))")
    python3 -I tools/cornerink/check.py "$ppm" "$(region_for "$2")" "$panel" "$field" 5 > "$TMPD/$1.check" 2>&1 && echo green || echo red
}

make_tree() { # <name>: the selected rim of a tile has half the plate radius (a second arc under the plate shape)
    local t="$TMPD/$1" f="kernel/user/fuiscene/fssurface.fi"
    git worktree add --detach "$t" HEAD > /dev/null 2>&1 || { bad "cannot create the counter-proof tree $t"; exit 1; }
    TREES="$TREES $t"
    sed -i 's/painter.round_ring(z, x as f64, y as f64, w as f64, h as f64, r as f64, 1.0, edge)/painter.round_ring(z, x as f64, y as f64, w as f64, h as f64, (r \/ 2) as f64, 1.0, edge)/' "$t/$f"
    cmp -s "$ROOT/$f" "$t/$f" && { bad "the counter-proof edit changed nothing"; exit 1; }
    ( cd "$t" && firnenv_prepare_old_tree . > /dev/null 2>&1 )
}
make_tree oldpaint

run_case s100d 1 dark "$ROOT" - &
run_case s150d 1.5 dark "$ROOT" "$EDID150" &
run_case s200d 2 dark "$ROOT" - &
run_case s100l 1 light "$ROOT" - &
run_case s150l 1.5 light "$ROOT" "$EDID150" &
run_case s200l 2 light "$ROOT" - &
run_case oldpaint 1.5 dark "$TMPD/oldpaint" "$EDID150" &
wait

declare -A SCALE=([s100d]=1 [s150d]=1.5 [s200d]=2 [s100l]=1 [s150l]=1.5 [s200l]=2 [oldpaint]=1.5)
for c in s100d s150d s200d s100l s150l s200l; do
    v=$(verdict $c ${SCALE[$c]})
    if [ "$v" = green ]; then ok "$c: no ink outside the tile and table shapes ($(grep -a INFO "$TMPD/$c.check"))"
    else bad "$c: $v ($(grep -a 'FAIL\|INFO' "$TMPD/$c.check" 2>/dev/null | head -2 | tr '\n' ' '))"; fi
done
v=$(verdict oldpaint 1.5)
if [ "$v" = red ]; then ok "counter-proof oldpaint: the check goes red"
else bad "counter-proof oldpaint: expected red, got $v"; fi
echo "CORNERINK: $pass passed, $fail failed"
[ "$fail" = 0 ]
