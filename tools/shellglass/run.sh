#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/shellglass/run.sh -- gate "one glass from one stylesheet": no shell surface paints its own colours, a foreign
# stylesheet is taken or refused as a whole, the bar keeps the coverage of its ink. Each half has a negative control.
# Host only; the pictures are tools/shellglass/pictures.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

tree() { # a private copy of the sources the oracle imports
    rm -rf "$T/$1"
    mkdir -p "$T/$1/kernel/user"
    cp -r kernel/user/fuiscene kernel/user/taskbar kernel/user/uitheme "$T/$1/kernel/user/"
    cp tools/shellglass/oracle.fi tools/shellglass/foreign.fss tools/shellglass/broken.fss "$T/$1/kernel/user/"
}
oracle() { # <tree>
    "$FIRNC" --profile=app "$T/$1/kernel/user/oracle.fi" -o "$T/$1/oracle" > "$T/$1/build.log" 2>&1 || return 2
    "$T/$1/oracle" > "$T/$1/out.log" 2>&1
}

tree good
oracle good
rc=$?
if [ $rc = 0 ]; then ok "stylesheet check and ink: $(grep -c '^OK' "$T/good/out.log") cases"; else
    bad "oracle rc=$rc"; grep -v '^OK' "$T/good/out.log" 2>/dev/null | head; head -20 "$T/good/build.log"; fi

tree nocontrast
sed -i 's/return thcolor.contrast(.*/return true/' "$T/nocontrast/kernel/user/fuiscene/lookfile/lookcolor.fi"
oracle nocontrast
[ $? = 1 ] && ok "control: without the contrast check the oracle is red" || bad "control: contrast check not measured"

if bash tools/shellglass/sources.sh "$ROOT" > "$T/src.log"; then ok "no shell surface has colours of its own"; else
    bad "a shell surface has its own look"; cat "$T/src.log"; fi

tree grey
printf '.popup { background: rgba(12, 20, 38, 0.82); }\n' >> "$T/grey/kernel/user/fuiscene/page/dark.fss"
for f in calpop.fi traypop.fi launcher/lntiles.fi barpop.fi osdcard.fi notify/notecard.fi widgetboard.fi; do
    mkdir -p "$(dirname "$T/grey/kernel/user/$f")"; cp "kernel/user/$f" "$T/grey/kernel/user/$f"; done
bash tools/shellglass/sources.sh "$T/grey" > "$T/grey.log"
[ $? = 1 ] && grep -q 'second pane colour' "$T/grey.log" && ok "control: a panel with its own colour is red" \
    || bad "control: an own panel colour went unseen"

tree plate
for f in calpop.fi traypop.fi launcher.fi barpop.fi osdcard.fi widgetboard.fi; do cp "kernel/user/$f" "$T/plate/kernel/user/$f"; done
cp -r kernel/user/launcher kernel/user/notify "$T/plate/kernel/user/"
printf 'fn old() { uisurface.paint(uisurface.K_CARD, 0, 0, 1, 1) }\n' >> "$T/plate/kernel/user/notify/notecard.fi"
bash tools/shellglass/sources.sh "$T/plate" > "$T/plate.log"
[ $? = 1 ] && grep -q 'theme plate inside a pane' "$T/plate.log" && ok "control: a theme plate inside a pane is red" \
    || bad "control: an opaque plate went unseen"

printf 'shellglass: %d passed, %d failed\n' $pass $fail
[ $fail = 0 ]
