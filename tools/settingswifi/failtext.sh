#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingswifi/failtext.sh -- gate: the Settings Wi-Fi page names why the last join failed (host preview, no QEMU).
#   bash tools/settingswifi/failtext.sh     (counter-proof: SETTINGSWIFI_OLD=<ref>, default: the tree
#   before the feature; SETTINGSWIFI_NOCP=1 skips it)
# fake=wififail: /proc/wlan says `fail=eap-no-method`; page 22 must show the catalogue text of that token (the same locale entry
# the quick settings flyout uses), not "Not connected. Pick a network." A page without a failure marks the network of the
# `conn` line as connected.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d)
OLD=""
trap 'cd "$ROOT"; [ -n "$OLD" ] && git worktree remove --force "$OLD" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
WANT=$(sed -n 's/^wlan\.fail\.eap-no-method = //p' locale/en/messages)
IDLE=$(sed -n 's/^settings\.wifi\.st\.idle = //p' locale/en/messages)
[ -n "$WANT" ] && [ -n "$IDLE" ] || { echo "catalogue entries missing"; exit 1; }

shows() { # <tree> <fake> <text> <out>
    mkdir -p "$4"
    bash "$1/tools/settingspreview/run.sh" 22 "fake=$2" out="$4" > "$4.log" 2>&1 && grep -qF "t=$3" "$4/page-22.log"
}

if shows "$ROOT" wififail "$WANT" "$T/a"; then ok "failed join: the status line carries the reason text"; else bad "reason text missing"; fi
if shows "$ROOT" wififail "$IDLE" "$T/b"; then bad "failed join still shows the idle text"; else ok "failed join: idle text is gone"; fi
if shows "$ROOT" wifi "Connected, secured" "$T/c"; then ok "no failure: the joined network reads as connected"; else bad "joined network not shown as connected"; fi
# The page follows the kernel's `conn` line, not /etc/wlan.conf: saved but not joined must not read as connected.
if shows "$ROOT" wifi,wifisaved "Saved, secured" "$T/d" && ! grep -qF "t=Connected, secured" "$T/d/page-22.log"; then ok "saved but not joined is not connected"; else bad "saved network reads as connected"; fi

if [ "${SETTINGSWIFI_NOCP:-0}" != 1 ]; then
    # A fixed point in history: a moving ref such as origin/main contains the feature as soon as it is merged.
    ADDED=$(git log --diff-filter=A --format=%H -- kernel/user/settings/setwififail.fi | tail -n 1)
    REF=${SETTINGSWIFI_OLD:-$ADDED^}
    OLD="$T/tree"
    git worktree add --detach "$OLD" "$REF" > /dev/null 2>&1
    rm -rf "$OLD/tools/settingspreview" && cp -r tools/settingspreview "$OLD/tools/settingspreview"
    if shows "$OLD" wififail "$WANT" "$T/cp"; then bad "tree before this change ($REF) already shows the reason"; else ok "tree before this change ($REF) is red"; fi
fi
printf '\nSETTINGSWIFIFAIL: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
