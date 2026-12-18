#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Surface state gate: the performance tiles of the task manager keep ONE corner shape in every state (rest, hover, pressed,
# selected, selected+hover, focus), hover gets lighter, selected is a tint with one rim, focus is a concentric ring.
# 100 %, 150 % (Surface EDID), 200 % dark and 100 % light, accent d64045. Counter-proof tree: five broken state painters.
#   bash tools/surfacestate/run.sh [<keep-dir>]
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
. tools/surfacestate/flat.sh
EDID150="edid=$(python3 -I tools/fracscale/edid.py 293 165)"
PANEL_PT=8
TILE_W_PT=188   # width of a performance tile node (kernel/user/taskmgr/tkbuild.fi)

# Layout of the Performance page: tile column geometry and click points per UI scale (the 150 % Surface EDID keeps the
# scale-1 layout, the 200 % window fills the screen).
geometry() { # <scale> -> "nav tile_x tile_ys away col_out col_in y0 y1"
    case "$1" in
        2) echo "176,208 574 153,305,457,609,761 1500,900 378 398 70 840" ;;
        *) echo "108,122 307 95,171,247,323,399 700,600 209 219 56 445" ;;
    esac
}

write_script() { # <file> <scale>
    local nav tx ys away; read -r nav tx ys away _ <<< "$(geometry "$2")"
    local y0 y1 y2 y3 y4; IFS=, read -r y0 y1 y2 y3 y4 <<< "$ys"
    cat > "$1" <<EOF
warte 25
klick $nav
warte 3
klick $nav
warte 3
fahre $away
warte 2
foto rest
fahre $tx,$y1
warte 2
foto hover
fahre $tx,$y0
warte 2
foto selhover
halte $tx,$y3
warte 2
foto pressed
loslassen
fahre $away
warte 2
foto rest2
klick $tx,$y0
fahre $away
warte 1
taste tab
warte 1
taste tab
warte 1
taste tab
warte 1
taste tab
warte 2
foto focus
EOF
}

run_case() { # <name> <scale> <mode> <tree> <extra>
    write_script "$TMPD/$1.txt" "$2"
    ( cd "$4" && DESIGNBUILD="$TMPD/$1.build" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$TMPD/$1" \
        accel=kvm tafel=nein res=1920x1080 mode="$3" accent=$ACCENT uiscale="$2" "extra=${5:+$5 }wigapp=/bin/taskmgr" \
        drehbuch="$TMPD/$1.txt" > "$TMPD/$1.log" 2>&1 < /dev/null )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$1"; cp "$TMPD/$1"/*.ppm "$KEEP/$1/" 2>/dev/null; }
}

# Counter-proof: every edit breaks one thing the gate claims; each must show up as its own claim.
make_tree() { # <name>
    local t="$TMPD/$1" f="kernel/user/fuiscene/fssurface.fi"
    git worktree add --detach "$t" HEAD > /dev/null 2>&1 || { bad "cannot create the counter-proof tree $t"; exit 1; }
    TREES="$TREES $t"
    sed -i -e 's/wash(x, y, w, h, clamp_radius(w, h, r), fscore.role_col(fsbase.R_TEXT), a)/wash(x, y, w, h, 2, fscore.role_col(fsbase.R_TEXT), a)/' \
        -e 's/^const HOVER_ALPHA: u64 = .*/const HOVER_ALPHA: u64 = 0/' \
        -e 's/^const SELECT_ALPHA: u64 = .*/const SELECT_ALPHA: u64 = 230/' \
        -e 's/painter.round_ring(z, x as f64, y as f64, w as f64, h as f64, r as f64, 1.0, edge)/painter.round_ring(z, x as f64, y as f64, w as f64, h as f64, (r \/ 2) as f64, 1.0, edge)/' "$t/$f"
    sed -i 's/h as f64, r as f64, 1.0,$/h as f64, (r \/ 2) as f64, 1.0,/' "$t/$f"
    sed -i 's/fssurface.rest_radius(e), st)/render.radius_of(c, e) as u64, st)/' "$t/kernel/user/fuiscene/fsdraw.fi"
    sed -i '/fssurface.focus_ring(e, r)/d' "$t/kernel/user/fuiscene/fsdraw.fi"
    for e in "$f" kernel/user/fuiscene/fsdraw.fi; do
        cmp -s "$ROOT/$e" "$t/$e" && { bad "the counter-proof edit changed nothing in $e"; exit 1; }
    done
    ( cd "$t" && firnenv_prepare_old_tree . > /dev/null 2>&1 )
}
make_tree broken

verdict() { # <name> <scale> <mode> -> runs check.py, output in $TMPD/<name>.check; returns its status
    local radius width
    radius=$(grep -a 'fuiscene: table-sel' "$TMPD/$1/serial.txt" 2> /dev/null | tail -1 | sed 's/.*scale_m=\([0-9]*\).*/\1/')
    [ -n "$radius" ] || { echo "no scale line in the serial log" > "$TMPD/$1.check"; return 2; }
    width=$(python3 -I -c "print(round($TILE_W_PT*$radius/1000))")
    radius=$(python3 -I -c "print(round($PANEL_PT*$radius/1000))")
    read -r _ _ _ _ co ci y0 y1 <<< "$(geometry "$2")"
    python3 -I tools/surfacestate/check.py "$TMPD/$1" "$2" "$3" "$radius" "$width" "$co" "$ci" "$y0" "$y1" > "$TMPD/$1.check" 2>&1
}

run_case s100d 1 dark "$ROOT" "" &
run_case s150d 1.5 dark "$ROOT" "$EDID150" &
run_case s200d 2 dark "$ROOT" "" &
run_case s100l 1 light "$ROOT" "" &
run_case broken 1 dark "$TMPD/broken" "" &
flat_run f100d 1 dark "$ROOT" &
flat_run f200d 2 dark "$ROOT" &
flat_run f100l 1 light "$ROOT" &
flat_run f200l 2 light "$ROOT" &
flat_run fbroken 1 dark "$TMPD/broken" &
wait

for c in "s100d 1 dark" "s150d 1.5 dark" "s200d 2 dark" "s100l 1 light"; do
    set -- $c
    if verdict "$1" "$2" "$3"; then ok "$1: one corner shape in every state ($(grep -a '^INFO' "$TMPD/$1.check" | tr '\n' ' '))"
    else bad "$1: $(grep -a '^FAIL' "$TMPD/$1.check" 2> /dev/null | head -3 | tr '\n' ' ')"; fi
done
verdict broken 1 dark
for claim in corner-ink hover-brightness selected-tint selected-rim focus-ring; do
    if grep -aq "^FAIL $claim" "$TMPD/broken.check"; then ok "counter-proof: the broken painters trip '$claim'"
    else bad "counter-proof: no '$claim' claim from the broken painters ($(head -2 "$TMPD/broken.check" | tr '\n' ' '))"; fi
done
for c in "f100d 1 dark" "f200d 2 dark" "f100l 1 light" "f200l 2 light"; do
    set -- $c
    if flat_verdict "$1" "$2" "$3"; then ok "$1: sidebar entry and search field keep one shape in every state ($(grep -a '^INFO' "$TMPD/$1.check" | tr '\n' ' '))"
    else bad "$1: $(grep -a '^FAIL\|^INFO' "$TMPD/$1.check" 2> /dev/null | head -3 | tr '\n' ' ')"; fi
done
flat_verdict fbroken 1 dark
for claim in corner-ink hover-brightness selected-tint selected-rim; do
    if grep -aq "^FAIL $claim" "$TMPD/fbroken.check"; then ok "counter-proof (Settings): the broken painters trip '$claim'"
    else bad "counter-proof (Settings): no '$claim' claim from the broken painters ($(head -2 "$TMPD/fbroken.check" | tr '\n' ' '))"; fi
done
# The search field is painted by the fUi library: no source mutant, so doctor the pictures of the good run instead.
python3 -I tools/surfacestate/flatmutate.py "$TMPD/f100d" "$TMPD/fdoctored" 1
python3 -I tools/surfacestate/flatcheck.py "$TMPD/fdoctored" 1 dark > "$TMPD/fdoctored.check" 2>&1
for claim in field-ink field-focus; do
    if grep -aq "^FAIL $claim" "$TMPD/fdoctored.check"; then ok "counter-proof (search field): doctored pictures trip '$claim'"
    else bad "counter-proof (search field): no '$claim' claim from doctored pictures ($(head -2 "$TMPD/fdoctored.check" | tr '\n' ' '))"; fi
done
# Ratchet: the old second ways (own hover wash / tile plate in fuiscene) must not come back; fssurface is the only owner.
if grep -rnE 'fn (hover_plate|tile_plate)|PLATE_(HOT|DOWN)_A|render\.radius_of\(' kernel/user/fuiscene kernel/user/fuiscene.fi | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' > "$TMPD/ratchet.txt" && [ -s "$TMPD/ratchet.txt" ]; then
    bad "second state painter in fuiscene: $(head -1 "$TMPD/ratchet.txt")"
else ok "fssurface is the only state painter in fuiscene"; fi
python3 -I tools/surfacestate/check.py --selftest | tail -1 | grep -q ' 0 failed' && ok "selftest of the measures" || bad "selftest of the measures"
python3 -I tools/surfacestate/flatcheck.py --selftest | tail -1 | grep -q ' 0 failed' && ok "selftest of the flat measures" || bad "selftest of the flat measures"
echo "SURFACESTATE: $pass passed, $fail failed"
[ "$fail" = 0 ]
