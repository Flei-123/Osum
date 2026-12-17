#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsmouse/migrate.sh -- gate: the Mouse page migrates the pre-checkbox /etc/mouse.conf (host preview, no QEMU).
#   bash tools/settingsmouse/migrate.sh      (counter-proof: origin/main, set SETTINGSMOUSE_OLD=<ref>; SETTINGSMOUSE_NOCP=1 skips it)
# The writer before "Enhance pointer precision" stored a level (`accel=0`) nobody chose against the new default (on). Opening
# page 15 must report accel=1 and store the file once; `accel=false` (box unticked) and a missing file must store nothing.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d)
OLD=""
trap 'cd "$ROOT"; [ -n "$OLD" ] && git worktree remove --force "$OLD" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
LINE='^settings: mouse speed=[0-9]+ accel=1 natural=0 gestures=0 ok=1 '

render() { # <tree> <fake> <out>
    bash "$1/tools/settingspreview/run.sh" 15 "fake=$2" out="$3" > "$3.log" 2>&1
}
stored() { grep -q '^settings: mouse ' "$1/page-15.log"; }

mkdir -p "$T/old" "$T/false" "$T/none"
if render "$ROOT" moldconf "$T/old" && grep -qE "$LINE" "$T/old/page-15.log"; then ok "accel=0 file: page reports accel=1 and stores it"; else bad "legacy accel=0 not migrated"; fi
if render "$ROOT" mfalseconf "$T/false" && ! stored "$T/false"; then ok "accel=false file (unticked): nothing stored"; else bad "accel=false file was stored or did not render"; fi
if render "$ROOT" mouse "$T/none" && ! stored "$T/none"; then ok "no conf file: nothing stored"; else bad "no conf file: the page stored something"; fi

if [ "${SETTINGSMOUSE_NOCP:-0}" != 1 ]; then
    REF=${SETTINGSMOUSE_OLD:-origin/main}
    OLD="$T/tree"
    git worktree add --detach "$OLD" "$REF" > /dev/null 2>&1
    rm -rf "$OLD/tools/settingspreview" && cp -r tools/settingspreview "$OLD/tools/settingspreview"
    mkdir -p "$T/cp"
    if render "$OLD" moldconf "$T/cp" && ! stored "$T/cp"; then ok "tree before this change ($REF) does not migrate (red proof)"; else bad "tree before this change migrated or did not render"; fi
fi
printf '\nSETTINGSMOUSE: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
