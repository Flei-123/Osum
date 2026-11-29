#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
[ -w /dev/kvm ] && export OSUM_ACCEL=kvm
OUT=$(mktemp -d)
OLD=$(mktemp -d)
cleanup() { git worktree remove --force "$OLD/tree" >/dev/null 2>&1; rm -rf "$OUT" "$OLD"; }
trap cleanup EXIT
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq notify"
pass=0; fail=0

cat > "$OUT/script.txt" <<'SEOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 6
foto before
serie key:scroll_lock 12 toast 100
SEOF

shot() {
    local tree=$1 name=$2
    (cd "$tree" && FIRNLIB="$tree/lib" EH_MKFS_EXTRA="/proc/" DESIGNBUILD="$OUT/$name.build" bash tools/design/eh6.sh "$OUT/$name" \
        res=1280x800 accel=kvm uiscale=1 tafel=nein progs="$PROGS" "extra=vfs" drehbuch="$OUT/script.txt" > "$OUT/$name.log" 2>&1)
    rm -rf "$OUT/$name.build"
}

judge() {
    echo "== $1"
    if [ ! -s "$OUT/$3/before.ppm" ]; then
        echo "  FAIL  no screenshot"; fail=$((fail+1)); return
    fi
    local best=""
    for n in toast-000 toast-001 toast-002 toast-003 toast-004 toast-005 toast-006 toast-007 toast-008 toast-009 toast-010 toast-011; do
        [ -s "$OUT/$3/$n.ppm" ] || continue
        if python3 -I tools/oshint/check.py "$2" "$OUT/$3/before.ppm" "$OUT/$3/$n.ppm" > "$OUT/$3/$n.verdict"; then
            best=$n
            break
        fi
    done
    if [ -n "$best" ]; then
        cat "$OUT/$3/$best.verdict"; pass=$((pass+1))
    else
        cat "$OUT/$3/toast-011.verdict" 2>/dev/null || echo "  FAIL  no screenshot"; fail=$((fail+1))
    fi
}

git worktree add --detach "$OLD/tree" origin/main >/dev/null 2>&1
shot "$ROOT" new
judge "scroll lock key shows the OSD card at the bottom centre" toast new
shot "$OLD/tree" old
judge "old taskbar: counter-proof, nothing at the bottom centre" elsewhere old
echo; echo "OSHINT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
