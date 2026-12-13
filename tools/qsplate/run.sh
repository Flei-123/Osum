#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Quick settings tiles keep their style after the panel was rebuilt many times (theme switches, reopening): no plate may appear
# behind a tile label. Scales 100 %, 150 % (Surface, EDID 293x165 mm) and 200 %.
#   bash tools/qsplate/run.sh [<keep-dir>]     QSPLATE_MUTANT=1 checks the counter-proof only
# Counter-proof: a tree without the flat tile style rules must turn the check red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
KEEP=${1:-}
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
TOGGLES=6

{
    echo "warteauf 'taskbar: steht|taskbar: geom' || 120"
    echo "warte 8"
    echo "taste meta_l-a"; echo "warteauf 'qs: open' || 30"; echo "warte 2"; echo "foto p00"
    for i in $(seq 1 $TOGGLES); do
        echo "klickauf qskachel5"; echo "warte 3"; echo "foto p0$i"
    done
    echo "taste esc"; echo "warte 2"; echo "taste meta_l-a"; echo "warte 3"; echo "foto p10"
} > "$TMPD/script.txt"

run_scale() { # <name> <scale> <tree> <machine args...>
    local name=$1 scale=$2 tree=$3; shift 3
    ( cd "$tree" && DESIGNBUILD="$TMPD/$name.build" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$TMPD/$name" accel=kvm tafel=nein \
        res=1920x1080 mode=${QSPLATE_MODE:-dark} drehbuch="$TMPD/script.txt" "$@" > "$TMPD/$name.log" 2>&1 )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$name"; cp "$TMPD/$name"/*.ppm "$TMPD/$name/serial.txt" "$KEEP/$name/" 2>/dev/null; }
}

verdict() { # <name> <scale>
    local d="$TMPD/$1"
    [ -s "$d/p10.ppm" ] || { echo "nopictures"; return; }
    python3 -I "$ROOT/tools/qsplate/check.py" "$d/serial.txt" "$2" "$d"/p*.ppm > "$TMPD/$1.check" 2>&1 && echo green || echo red
}

if [ -z "${QSPLATE_MUTANT:-}" ]; then
    run_scale s100 1 "$ROOT" uiscale=1 &
    run_scale s150 1.5 "$ROOT" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)" &
    run_scale s200 2 "$ROOT" uiscale=2 &
    # Surface state of 13.12.2026: LIGHT scheme at 150 %, panel opened again and again
    QSPLATE_MODE=light run_scale s150l 1.5 "$ROOT" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)" &
fi
# Counter-proof tree: the rules that make flat tiles transparent are never added.
MUT="$TMPD/mutant"
git worktree add --detach "$MUT" HEAD > /dev/null 2>&1 || { bad "cannot create the counter-proof tree"; exit 1; }
trap 'cd "$ROOT"; git worktree remove --force "$MUT" > /dev/null 2>&1; rm -rf "$TMPD"' EXIT
cp "$ROOT"/kernel/user/fuiscene/*.fi "$MUT/kernel/user/fuiscene/"
sed -i 's/    if fsbase.first_in_build(fsbase.MARK_FLAT) {/    if false {/' "$MUT/kernel/user/fuiscene/fscore.fi"
cmp -s "$ROOT/kernel/user/fuiscene/fscore.fi" "$MUT/kernel/user/fuiscene/fscore.fi" && { bad "the counter-proof tree is not different"; exit 1; }
( cd "$MUT" && firnenv_prepare_old_tree . > /dev/null 2>&1 )
run_scale mut 1.5 "$MUT" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)" &
wait

if [ -z "${QSPLATE_MUTANT:-}" ]; then
    for s in "s100 1" "s150 1.5" "s200 2" "s150l 1.5"; do
        set -- $s
        v=$(verdict "$1" "$2")
        if [ "$v" = green ]; then ok "$1: the labels stay free of plates through $TOGGLES theme switches and a reopen"
        else bad "$1: $v ($(grep -a FAIL "$TMPD/$1.check" | head -2 | tr '\n' ' '))"; fi
    done
fi
v=$(verdict mut 1.5)
if [ "$v" = red ]; then ok "counter-proof: without the flat tile rules the check goes red"
else bad "counter-proof: the mutant tree gave '$v'"; fi
echo "QSPLATE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
