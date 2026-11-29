#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); fi
MUTANT_TREE="$OUT/mutant-tree"
cleanup() { git worktree remove --force "$MUTANT_TREE" > /dev/null 2>&1; }
trap cleanup EXIT
mkdir -p "$OUT"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
. tools/lib/mutant.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

drehbuch() {
    cat <<DRE
warte 12
klick 24,1060
warte 3
klickauf start_Settings
warte 12
warteauf settings: nav route=settings://personalization page=0 || 90
warte 3
foto idle
klick 324,214
warte 3
foto click
taste tab
warte 3
foto tab
DRE
}

run_tree() {
    local tree=$1 name=$2
    drehbuch > "$OUT/$name.txt"
    mkdir -p "$OUT/$name"
    (cd "$tree" && DESIGNBUILD="$OUT/build-$name" bash tools/design/audit.sh "$OUT/$name" accel=kvm uitrace=yes gpu=vmsvga extra=disp \
        uiscale=1 res=1920x1080 halt=200 drehbuch="$OUT/$name.txt" > "$OUT/$name.audit.log" 2>&1)
}

mutant_tree "$MUTANT_TREE" kernel/user/fuiscene/fsfocus.fi ring_visible "return true" || { bad "mutant tree failed"; echo "FOCUSVIS: $pass passed, $fail failed"; exit 1; }
run_tree "$ROOT" new &
run_tree "$MUTANT_TREE" mutant &
wait

for n in new mutant; do
    echo "== $n =="
    python3 -I tools/focusvis/check.py "$OUT/$n" | sed 's/^/  | /'
done
python3 -I tools/focusvis/check.py "$OUT/new" > "$OUT/new.txt"; new_status=$?
python3 -I tools/focusvis/check.py "$OUT/mutant" > "$OUT/mutant.txt"; mutant_status=$?
[ $new_status -eq 0 ] && ok "no ring at idle and after a mouse click, a 2 px ring around the next button after Tab" || bad "new tree: $(grep -a FAIL "$OUT/new.txt" | head -2 | tr '\n' ';')"
[ $mutant_status -ne 0 ] && ok "counter-probe: with the ring always visible the check fails" || bad "counter-probe: the mutant passes, the check measures nothing"
echo "FOCUSVIS: $pass passed, $fail failed"
[ "$fail" = 0 ]
