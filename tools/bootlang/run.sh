#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/bootlang/run.sh -- the osboot menu follows `lang` of osboot.cfg (de / en).
#
#   /root/jarvis/bin/heavy bash tools/bootlang/run.sh
#
#   A  `lang de`   -> German head and hint, German entry hint
#   B  `lang en`   -> English head and hint
#   C  no lang     -> English (default)
#   D  `lang fr`   -> English (unknown code falls back, config stays valid)
# Each case boots a stick with `menu shown`, `timeout 30` so the menu stays visible.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
cd "$(dirname "$0")/../.."
. tools/bootloader/lib.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$OSB_CODE" ] && [ -f "$OSB_VARS" ] || { echo "BOOTLANG: OVMF firmware missing"; exit 1; }
D=$(mktemp -d /root/abbilder/bootlang.XXXXXX)
[ -n "${KEEP:-}" ] || trap 'rm -rf "$D"' EXIT
osb_prepare "$D" || { echo "BOOTLANG: prepare failed"; exit 1; }

menu_case() {
    local name=$1 lang=$2 want=$3 absent=$4 label=$5
    local args=(--menu shown --timeout 30)
    [ -n "$lang" ] && args+=(--lang "$lang")
    python3 tools/bootloader/mkcfg.py "$D/stick.cfg" "$D/$name.cfg" "${args[@]}" --logo /osboot.logo || { bad "$label: mkcfg"; return; }
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    OSB_TAIL=2 osb_boot "$D" "$name" "$D/$name.base" q35 ehci 40 "$want"
    rm -f "$D/$name.base"
    local t="$D/$name.txt"
    grep -aq "$want" "$t" && ok "$label: menu head '$want'" || bad "$label: menu head '$want' missing"
    grep -aq "$absent" "$t" && bad "$label: wrong-language text '$absent' shown" || ok "$label: no '$absent'"
    grep -aq "config is broken" "$t" && bad "$label: config rejected" || ok "$label: config accepted"
}

menu_case de   de "Startauswahl:" "Boot entries:" "A lang de"
menu_case en   en "Boot entries:" "Startauswahl:" "B lang en"
menu_case none "" "Boot entries:" "Startauswahl:" "C no lang line"
menu_case fr   fr "Boot entries:" "Startauswahl:" "D unknown lang"

echo "BOOTLANG: $pass passed, $fail failed"
[ "$fail" = 0 ]
