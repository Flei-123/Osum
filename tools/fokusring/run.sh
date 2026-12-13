#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Editor text field focus look at 100 %, 150 % (Surface, EDID 293x165 mm) and 200 %, dark and light:
#   * after a mouse click: no ring and no coloured pixel at the field corners (focus-visible = keyboard only)
#   * after a navigation key: an accent ring along the field border
# Counter-proofs at 150 %: the old paint (generic list ring peeks out at the corners after a click) and a ring that also
# shows after a mouse click must both turn the check red.
#   bash tools/fokusring/run.sh [<keep-dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
KEEP=${1:-}
TMPD=$(mktemp -d)
trap 'cd "$ROOT"; for t in $TREES; do git worktree remove --force "$t" > /dev/null 2>&1; done; rm -rf "$TMPD"' EXIT
TREES=""
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
CLICK_X=500; CLICK_Y=400
PROBE_X=500; PROBE_Y=520   # inside the text area, below the mouse pointer left by the click
printf 'line one\nline two\nline three\n' > "$TMPD/probe.txt"
{
    echo "warteauf 'nedit: tab' || 150"; echo "warte 4"
    echo "klick $CLICK_X,$CLICK_Y"; echo "warte 2"; echo "foto mouse"
    echo "taste left"; echo "warte 2"; echo "foto keyboard"
} > "$TMPD/script.txt"
EDID150="extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)"

run_case() { # <name> <scale> <mode> <tree> <edid arg or ->
    local name=$1 scale=$2 mode=$3 tree=$4 edid=$5 wig="wigapp=/bin/nedit,/probe.fi" extra
    extra="$wig"
    [ "$edid" != "-" ] && extra="${edid#extra=} $wig"
    ( cd "$tree" && DESIGNBUILD="$TMPD/$name.build" EH_MKFS_EXTRA="/probe.fi=$TMPD/probe.txt@0644" \
        /root/jarvis/bin/heavy bash tools/design/eh6.sh "$TMPD/$name" accel=kvm tafel=nein res=1920x1080 mode="$mode" \
        uiscale="$scale" moreprogs=nedit "extra=$extra" drehbuch="$TMPD/script.txt" > "$TMPD/$name.log" 2>&1 )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$name"; cp "$TMPD/$name"/*.ppm "$KEEP/$name/" 2>/dev/null; }
}

verdict() { # <name>
    local d="$TMPD/$1"
    [ -s "$d/keyboard.ppm" ] || { echo "nopictures"; return; }
    python3 -I tools/fokusring/check.py "$d/mouse.ppm" "$d/keyboard.ppm" $PROBE_X $PROBE_Y > "$TMPD/$1.check" 2>&1 && echo green || echo red
}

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
# The paint before the fix: plate radius from the panel token, no own ring, generic list ring after every click.
OLD_PAINT='s/render.radius_of(c, e) as u64, widget.w_is_focus(e))/fscore.rtok(8), false)/'
RING_ON_CLICK='/    if fsctl.ed_slot_of_node(i) != fsbase.NO_SLOT {/,/^    }/d'
make_tree oldpaint fsdraw.fi "$OLD_PAINT" fsfocus.fi "$RING_ON_CLICK"
make_tree ringclick fsfocus.fi "$RING_ON_CLICK"

run_case s100 1 dark "$ROOT" - &
run_case s150 1.5 dark "$ROOT" "$EDID150" &
run_case s200l 2 light "$ROOT" - &
run_case oldpaint 1.5 dark "$TMPD/oldpaint" "$EDID150" &
run_case ringclick 1.5 dark "$TMPD/ringclick" "$EDID150" &
wait

for c in s100 s150 s200l; do
    v=$(verdict $c)
    if [ "$v" = green ]; then ok "$c: no ring after a click, accent ring after a navigation key"
    else bad "$c: $v ($(grep -a FAIL "$TMPD/$c.check" | head -2 | tr '\n' ' '))"; fi
done
for c in oldpaint ringclick; do
    v=$(verdict $c)
    if [ "$v" = red ]; then ok "counter-proof $c: the check goes red"
    else bad "counter-proof $c: gave '$v'"; fi
done
echo "FOKUSRING: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
