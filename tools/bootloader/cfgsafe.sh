#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# osboot must boot unattended whatever state osboot.cfg is in: empty, cut off mid-line, no timeout, default out of range.
# Counter-proof: the osboot of OLD_REF (before the fix) waits for ever / gives up on the same input.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootloader/lib.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$OSB_CODE" ] && [ -f "$OSB_VARS" ] || { echo "CFGSAFE: OVMF firmware missing"; exit 1; }
D=$(mktemp -d /root/abbilder/osbootcfgsafe.XXXXXX)
trap 'git worktree remove --force "$D/oldsrc" 2>/dev/null; rm -rf "$D"' EXIT
osb_prepare "$D" || { echo "CFGSAFE: prepare failed"; exit 1; }
LOGIN="glogin: rect"
MENU="Boot entries"
OLD_REF=${OLD_REF:-fc8ee9a40}

# Boots an image whose ESP carries `cfg` as osboot.cfg (and `bak` as osboot.bak when given); login must be reached.
login_case() {
    local name=$1 cfg=$2 bak=$3 label=$4 want=${5:-}
    echo "== $label =="
    osb_with_cfg "$D" "$name" "$cfg"
    [ -z "$bak" ] || mcopy -i "$D/$name.base@@$OSB_OFF" -o "$bak" ::osboot.bak
    osb_boot "$D" "$name" "$D/$name.base" q35 ehci 90 "$LOGIN"
    rm -f "$D/$name.base"
    grep -aq "$LOGIN" "$D/$name.txt" && ok "$label: login reached (${OSB_MS} ms)" || bad "$label: login not reached"
    [ -z "$want" ] || { grep -aq "$want" "$D/$name.txt" && ok "$label: message '$want'" || bad "$label: message '$want' missing"; }
}

# Same input, but the image boots with `loader` instead of the current osboot; login must NOT show up within `secs`.
stuck_case() {
    local name=$1 cfg=$2 loader=$3 secs=$4 keys=$5 label=$6
    echo "== $label =="
    osb_with_cfg "$D" "$name" "$cfg"
    mcopy -i "$D/$name.base@@$OSB_OFF" -o "$loader" ::EFI/BOOT/BOOTX64.EFI
    osb_start "$D" "$name" "$D/$name.base" q35 ehci
    if [ -n "$keys" ]; then
        osb_wait_text "$D" "$name" "$MENU" 40 || bad "$label: menu did not show"
        sleep 1
        for k in $keys; do osb_hmp "$D" "$name" "sendkey $k" 0.3; done
    fi
    osb_wait_text "$D" "$name" "$LOGIN" "$secs" && bad "$label: login reached" || ok "$label: no login within ${secs} s"
    osb_stop "$D" "$name"
    rm -f "$D/$name.base"
}

python3 tools/bootloader/mkcfg.py "$D/stick.cfg" "$D/shown.cfg" --menu shown --timeout 3 --logo /osboot.logo > /dev/null
python3 tools/bootloader/mkcfg.py "$D/stick.cfg" "$D/good.cfg" --menu hidden --keywait 300 --timeout 0 --logo /osboot.logo > /dev/null
: > "$D/empty.cfg"
printf 'timeout 0\ndefault 1\nentry Or' > "$D/cut-title.cfg"
{ cat "$D/good.cfg"; printf 'timeo'; } > "$D/cut-tail.cfg"
{ printf 'timeout\ndefault\n'; cat "$D/good.cfg"; } > "$D/no-values.cfg"
sed '/^timeout /d' "$D/shown.cfg" > "$D/no-timeout.cfg"
sed 's/^default .*/default abc/' "$D/good.cfg" > "$D/default-word.cfg"
sed 's/^timeout .*/timeout -1/' "$D/shown.cfg" > "$D/forever.cfg"

login_case empty "$D/empty.cfg" "$D/good.cfg" "empty osboot.cfg, osboot.bak present" "using osboot.bak"
login_case cuttitle "$D/cut-title.cfg" "$D/good.cfg" "osboot.cfg cut off inside the first entry title" "using osboot.bak"
login_case cuttail "$D/cut-tail.cfg" "" "osboot.cfg with a cut-off last key" "unreadable config line"
login_case novalues "$D/no-values.cfg" "" "timeout/default lines without value" "unreadable config line"
login_case defword "$D/default-word.cfg" "" "default is not a number"
login_case notimeout "$D/no-timeout.cfg" "" "menu shown, no timeout line (built-in default)" "$MENU"

echo "== stray key in the countdown does not stop it =="
osb_with_cfg "$D" stray "$D/shown.cfg"
osb_start "$D" stray "$D/stray.base" q35 ehci
osb_wait_text "$D" stray "$MENU" 40 || bad "stray key: menu did not show"
sleep 1
for k in a ctrl shift; do osb_hmp "$D" stray "sendkey $k" 0.3; done
osb_wait_text "$D" stray "$LOGIN" 90 && ok "stray key: countdown still boots to login" || bad "stray key: login not reached"
osb_stop "$D" stray
rm -f "$D/stray.base"

echo "== explicit timeout -1 waits, Enter boots =="
osb_with_cfg "$D" forever "$D/forever.cfg"
osb_start "$D" forever "$D/forever.base" q35 ehci
osb_wait_text "$D" forever "$MENU" 40 || bad "timeout -1: menu did not show"
osb_wait_text "$D" forever "$LOGIN" 25 && bad "timeout -1: booted without a key" || ok "timeout -1: still waiting after 25 s"
osb_hmp "$D" forever "sendkey ret" 0.5
osb_wait_text "$D" forever "$LOGIN" 90 && ok "timeout -1: Enter boots to login" || bad "timeout -1: login not reached after Enter"
osb_stop "$D" forever
rm -f "$D/forever.base"

echo "== counter-proof: osboot before the fix ($OLD_REF) =="
git worktree add --detach "$D/oldsrc" "$OLD_REF" > /dev/null 2>&1
bash tools/bootloader/build.sh "$D/old.efi" "$D/oldsrc" > /dev/null 2>&1 || bad "old osboot build failed"
stuck_case oldkey "$D/shown.cfg" "$D/old.efi" 40 "a ctrl shift" "old osboot: a stray key freezes the countdown"
stuck_case oldcut "$D/cut-tail.cfg" "$D/old.efi" 40 "" "old osboot: cut-off config line is fatal"
stuck_case oldempty "$D/empty.cfg" "$D/old.efi" 40 "" "old osboot: empty config, no entry"

echo "CFGSAFE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
