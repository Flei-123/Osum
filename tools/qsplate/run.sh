#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Quick settings tiles keep their style after the panel was rebuilt many times (theme switches, reopening): no plate may appear
# behind a tile label. Scales 100 %, 150 % (Surface, EDID 293x165 mm) and 200 %, dark and light.
#   bash tools/qsplate/run.sh [<keep-dir>]     QSPLATE_MUTANT=1 checks the counter-proofs only
# Counter-proofs: a tree without the flat tile style rules must turn the check red. A tree whose rules are missing only in the
# window's first build ("late") must be green after the reopen -- and red again without transreg_set_fresh_style (r1668:
# the transition registry restored the first frame's button plate for the life of the process).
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

verdict() { # <name> <scale> [after-first: skip p00, painted before the late rules existed]
    local d="$TMPD/$1" pics
    [ -s "$d/p10.ppm" ] || { echo "nopictures"; return; }
    pics=$(ls "$d"/p*.ppm)
    [ "${3:-}" = after-first ] && pics=$(ls "$d"/p*.ppm | grep -v '/p00.ppm$')
    python3 -I "$ROOT/tools/qsplate/check.py" "$d/serial.txt" "$2" $pics > "$TMPD/$1.check" 2>&1 && echo green || echo red
}

if [ -z "${QSPLATE_MUTANT:-}" ]; then
    run_scale s100 1 "$ROOT" uiscale=1 &
    run_scale s150 1.5 "$ROOT" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)" &
    run_scale s200 2 "$ROOT" uiscale=2 &
    # Surface state of 13.12.2026: LIGHT scheme at 150 %, panel opened again and again
    QSPLATE_MODE=light run_scale s150l 1.5 "$ROOT" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)" &
    QSPLATE_MODE=light run_scale s100l 1 "$ROOT" uiscale=1 &
    QSPLATE_MODE=light run_scale s200l 2 "$ROOT" uiscale=2 &
fi
# Counter-proof trees: a copy of HEAD with the working fuiscene files and one edit to fscore.fi / fsrun.fi.
TREES=""
trap 'cd "$ROOT"; for t in $TREES; do git worktree remove --force "$t" > /dev/null 2>&1; done; rm -rf "$TMPD"' EXIT
make_tree() { # <name> <file> <sed program> [<file> <sed program>]...
    local t="$TMPD/$1"; shift
    git worktree add --detach "$t" HEAD > /dev/null 2>&1 || { bad "cannot create the counter-proof tree $t"; exit 1; }
    TREES="$TREES $t"
    cp "$ROOT"/kernel/user/fuiscene/*.fi "$t/kernel/user/fuiscene/"
    while [ $# -ge 2 ]; do
        sed -i "$2" "$t/kernel/user/fuiscene/$1"
        cmp -s "$ROOT/kernel/user/fuiscene/$1" "$t/kernel/user/fuiscene/$1" && { bad "the counter-proof edit to $1 changed nothing"; exit 1; }
        shift 2
    done
    ( cd "$t" && firnenv_prepare_old_tree . > /dev/null 2>&1 )
}
EDID150="extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)"
NO_RULES='s/    if fsbase.first_in_build(fsbase.MARK_FLAT) {/    if false {/'
LATE_RULES='s/    if fsbase.first_in_build(fsbase.MARK_FLAT) {/    if fsbase.S.s_paints > 0 \&\& fsbase.first_in_build(fsbase.MARK_FLAT) {/'
NO_FRESH='/anim.transreg_set_fresh_style(fscore.transreg())/d'
make_tree mutant fscore.fi "$NO_RULES"
make_tree late fscore.fi "$LATE_RULES"
make_tree latestale fscore.fi "$LATE_RULES" fsrun.fi "$NO_FRESH"
run_scale mut 1.5 "$TMPD/mutant" "$EDID150" &
run_scale late 1.5 "$TMPD/late" "$EDID150" &
run_scale latestale 1.5 "$TMPD/latestale" "$EDID150" &
wait

if [ -z "${QSPLATE_MUTANT:-}" ]; then
    for s in "s100 1" "s150 1.5" "s200 2" "s150l 1.5" "s100l 1" "s200l 2"; do
        set -- $s
        v=$(verdict "$1" "$2")
        if [ "$v" = green ]; then ok "$1: the labels stay free of plates through $TOGGLES theme switches and a reopen"
        else bad "$1: $v ($(grep -a FAIL "$TMPD/$1.check" | head -2 | tr '\n' ' '))"; fi
    done
fi
v=$(verdict mut 1.5)
if [ "$v" = red ]; then ok "counter-proof: without the flat tile rules the check goes red"
else bad "counter-proof: the mutant tree gave '$v'"; fi
v=$(verdict late 1.5 after-first)
if [ "$v" = green ]; then ok "rules missing only in the first build: the tiles are flat once the rules are there"
else bad "late rules: $v ($(grep -a FAIL "$TMPD/late.check" | head -2 | tr '\n' ' '))"; fi
v=$(verdict latestale 1.5 after-first)
if [ "$v" = red ]; then ok "counter-proof: without transreg_set_fresh_style the first frame's plate sticks (red)"
else bad "counter-proof: the stale-registry tree gave '$v'"; fi
echo "QSPLATE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
