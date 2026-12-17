#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingstp/migrate.sh -- gate: the Touchpad page migrates the 16-key /etc/touchpad.conf (host preview, no QEMU).
#   bash tools/settingstp/migrate.sh      (counter-proof: origin/main, set SETTINGSTP_OLD=<ref>; SETTINGSTP_NOCP=1 skips it)
# The old writer left `tap2=false` nobody chose. Opening page 30 must report tap2=1 (slot 1 of `settings: touchpad`) and store the
# full file once; a current file (fake=touchpad alone) must not trigger any store.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d)
OLD=""
trap 'cd "$ROOT"; [ -n "$OLD" ] && git worktree remove --force "$OLD" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
LINE='^settings: touchpad ([0-9]+,){28}[0-9]+ i=1 ok=1$'

render() { # <tree> <fake> <out>
    bash "$1/tools/settingspreview/run.sh" 30 "fake=$2" out="$3" > "$3.log" 2>&1
}
migrated() { # <out> -> true when the page stored a file with tap2=1
    grep -E "$LINE" "$1/page-30.log" | head -1 | awk -F'[ ,]' '{exit !($4 == 1)}'
}

mkdir -p "$T/old" "$T/new"
if render "$ROOT" tpoldconf,touchpad "$T/old" && migrated "$T/old"; then ok "16-key file with tap2=false: page reports tap2=1 and stores the full file"; else bad "legacy file not migrated"; fi
render "$ROOT" touchpad "$T/new"
if grep -q "^settings: touchpad " "$T/new/page-30.log"; then bad "no conf file: the page stored something"; else ok "no conf file: nothing stored"; fi

if [ "${SETTINGSTP_NOCP:-0}" != 1 ]; then
    REF=${SETTINGSTP_OLD:-origin/main}
    OLD="$T/tree"
    git worktree add --detach "$OLD" "$REF" > /dev/null 2>&1
    rm -rf "$OLD/tools/settingspreview" && cp -r tools/settingspreview "$OLD/tools/settingspreview"
    mkdir -p "$T/cp"
    if render "$OLD" tpoldconf,touchpad "$T/cp" && ! migrated "$T/cp"; then ok "tree before this change ($REF) does not migrate (red proof)"; else bad "tree before this change migrated or did not render"; fi
fi
printf '\nSETTINGSTPCONF: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
