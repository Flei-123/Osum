#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `intelgpucomp`: the compositor hook in front of fb.fill / fb.blit (kernel/gfx/fb/fbdraw.fi accel_attach) must draw
# the same pixels whether an accelerator takes a rectangle or declines it (the CPU loop runs then). No Intel GPU is
# needed: the test word `intelgpucompsw` attaches a software accelerator that takes every eligible rectangle itself and
# declines every third one, runs the same scripted fills and copies once without and once with it into two scratch
# buffers and prints `igcomp: selftest ops=N declined=M equal=E` (kernel/drv/gpu/intel/igcompsw.fi).
# Counter-proofs: a tree whose accelerator draws a wrong colour and a tree whose fb hook swaps source and destination of
# a copy must both print equal=0.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
summary_begin INTELGPUCOMP
export FIRNLIB="$ROOT/lib"
OUT=$(mktemp -d)
MUT=$(mktemp -d)
trap 'summary_guard; git worktree remove --force "$MUT/color" >/dev/null 2>&1; git worktree remove --force "$MUT/swap" >/dev/null 2>&1; rm -rf "$MUT" "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# boot <tree> <name>: desktop boot with the test word; the serial log lands in $OUT/<name>/serial.txt
boot() {
    ( cd "$1" && bash tools/alltag/build.sh "$OUT/$2" uitrace=yes warten=12 extra="intelgpucompsw" ) > "$OUT/$2.log" 2>&1
}

selftest_line() { grep -a '^igcomp: selftest' "$OUT/$1/serial.txt" 2>/dev/null | tail -1; }
field_of() { printf '%s' "$1" | sed -n "s/.*$2=\([0-9]*\).*/\1/p"; }

# expect <name> <label> <equal: 1|0>
expect() {
    local line ops declined equal
    line=$(selftest_line "$1")
    [ -n "$line" ] || { bad "$2: no selftest line on the serial log"; return; }
    ops=$(field_of "$line" ops); declined=$(field_of "$line" declined); equal=$(field_of "$line" equal)
    [ "${ops:-0}" -gt 0 ] && ok "$2: the accelerator drew $ops rectangles" || bad "$2: the accelerator never drew ($line)"
    [ "${declined:-0}" -gt 0 ] && ok "$2: the CPU loop drew $declined declined rectangles" || bad "$2: nothing was declined ($line)"
    [ "${equal:-x}" = "$3" ] && ok "$2: equal=$equal" || bad "$2: equal=${equal:-none}, expected $3 ($line)"
}

echo "== real tree =="
boot "$ROOT" real
expect real "accelerated and CPU pixels" 1

echo "== counter-proof 1: the software accelerator draws a wrong colour =="
git worktree add --detach "$MUT/color" HEAD >/dev/null 2>&1 || bad "mutant tree color"
sed -i 's/octets.st32(pixel_addr(state, x + col, y + row), 0, color)/octets.st32(pixel_addr(state, x + col, y + row), 0, color + 1)/' "$MUT/color/kernel/drv/gpu/intel/igcompsw.fi"
grep -q 'color + 1)' "$MUT/color/kernel/drv/gpu/intel/igcompsw.fi" || bad "mutation 1 did not apply"
boot "$MUT/color" color
expect color "wrong colour" 0

echo "== counter-proof 2: fb.blit hands the accelerator source and destination swapped =="
git worktree add --detach "$MUT/swap" HEAD >/dev/null 2>&1 || bad "mutant tree swap"
sed -i 's/if accel_copy(state, sx, sy, dx, dy, w, h) {/if accel_copy(state, dx, dy, sx, sy, w, h) {/' "$MUT/swap/kernel/gfx/fb/fbdraw.fi"
grep -q 'accel_copy(state, dx, dy, sx, sy, w, h)' "$MUT/swap/kernel/gfx/fb/fbdraw.fi" || bad "mutation 2 did not apply"
boot "$MUT/swap" swap
expect swap "swapped copy arguments" 0

summary_emit "$pass" "$fail" 9
