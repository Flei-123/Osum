#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsstruct/run.sh -- gate: Mouse and Touchpad are sibling pages, no entry is on both (Windows 11 layout).
#   bash tools/settingsstruct/run.sh      (host only, seconds)
# Counter-proof: a planted touchpad row on the Mouse page must turn check.py red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
if python3 -I tools/settingsstruct/check.py "$ROOT" > "$T/out.log" 2>&1; then ok "no entry on both pages, Mouse page free of touchpad entries"; else bad "structure"; cat "$T/out.log"; fi
mkdir -p "$T/mut/kernel/user/settings" "$T/mut/locale/en"
cp kernel/user/settings/setpadpage.fi "$T/mut/kernel/user/settings/"
cp locale/en/messages "$T/mut/locale/en/"
sed 's|"settings.mouse.speed\\0"|"settings.touchpad.speed\\0"|' kernel/user/settings/setinput.fi > "$T/mut/kernel/user/settings/setinput.fi"
if python3 -I tools/settingsstruct/check.py "$T/mut" > /dev/null 2>&1; then bad "counter-proof: planted touchpad row not detected"; else ok "counter-proof: planted touchpad row on the Mouse page is red"; fi
echo "SETTINGSSTRUCT-GATE: $pass passed, $fail failed"
[ "$fail" = 0 ]
