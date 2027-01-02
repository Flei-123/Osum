#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/splashlate/run.sh -- gate splashlate: a boot spinner frame that overlaps the handover to the desktop is painted over
# (otherwise its black box stays in the screen until something damages it). Host test of the real bootsplash.fi with a
# negative control; the race itself cannot be provoked in a VM boot (gate ksplash covers the boot path).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh; summary_begin SPLASHLATE
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
SRC=kernel/gfx/bootsplash.fi

# build <name> <bootsplash.fi>: 0 = the test program exists.
build() {
    local t="$D/$1"
    mkdir -p "$t/bootanim"
    cp -r tools/splashlate/stubs/. tools/splashlate/oracle.fi "$t/"
    cp "$2" "$t/gfx/bootsplash.fi"
    cp lib/bootanim/spinner.fi "$t/bootanim/"
    cp kernel/lib/tscdelta.fi "$t/lib/"
    FIRNLIB="$t" "$FIRNC" --profile=kernel -c "$t/oracle.fi" -o "$t/o.o" > "$t/build.txt" 2>&1 &&
        cc -no-pie tools/splashlate/main.c "$t/o.o" -o "$t/run" >> "$t/build.txt" 2>&1
}

if build real "$SRC"; then
    "$D/real/run" && ok "a handover during a spinner frame asks for one more repaint" || bad "late spinner frame stays on the screen"
else
    bad "build"; head -20 "$D/real/build.txt"
fi

sed 's/put(S_STRAY, 1)/put(S_STRAY, 0)/' "$SRC" > "$D/forget.fi"
if cmp -s "$SRC" "$D/forget.fi"; then bad "control: the sed changed nothing"
elif ! build forget "$D/forget.fi"; then bad "control: the mutant does not build"; head -10 "$D/forget/build.txt"
elif "$D/forget/run" > /dev/null; then bad "control: test stays green"
else ok "control: without the repaint request the test goes red"; fi

summary_emit "$pass" "$fail" 2
