#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootloader/lib.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$OSB_CODE" ] && [ -f "$OSB_VARS" ] || { echo "ROBUST: OVMF firmware missing"; exit 1; }
D=$(mktemp -d /root/abbilder/osbootrobust.XXXXXX)
trap 'git worktree remove --force "$D/oldsrc" 2>/dev/null; rm -rf "$D"' EXIT
osb_prepare "$D" || { echo "ROBUST: prepare failed"; exit 1; }
LOGIN="glogin: rect"

python3 tools/bootloader/mkcfg.py "$D/stick.cfg" "$D/esp.cfg" --menu hidden --keywait 300 --logo /osboot.logo > /dev/null
[ "$(grep -c '^entry ' "$D/esp.cfg")" -ge 2 ] && ok "mkcfg: boot entries are in osboot.cfg itself" || bad "mkcfg: no entries in osboot.cfg"
sed 's#^kernel .*#kernel /missing.mb#' "$D/esp.cfg" > "$D/stale.cfg"

boot_case() {
    local name=$1 cfg=$2 label=$3 want=$4
    echo "== $label =="
    osb_with_cfg "$D" "$name" "$cfg"
    OSB_TAIL=2 osb_boot "$D" "$name" "$D/$name.base" q35 ehci 90 "$want"
    rm -f "$D/$name.base"
    grep -aq "$want" "$D/$name.txt" && ok "$label: '$want'" || bad "$label: '$want' missing"
}

boot_case espcfg "$D/esp.cfg" "stick layout: osboot.cfg with the boot entries" "$LOGIN"
boot_case stale "$D/stale.cfg" "stale entry: error names the kernel" "kernel not found: /missing.mb"

echo "== osboot.cfg missing: diagnostic lines =="
cp "$D/stick.img" "$D/nocfg.base"
mdel -i "$D/nocfg.base@@$OSB_OFF" ::osboot.cfg
OSB_TAIL=3 osb_boot "$D" nocfg "$D/nocfg.base" q35 ehci 40 "returning to firmware"
rm -f "$D/nocfg.base"
for want in "cannot read /osboot.cfg at open NOT_FOUND" "volume: OSUMEFI" "device: " "image: "; do
    grep -aq "$want" "$D/nocfg.txt" && ok "diagnostic: '$want'" || bad "diagnostic: '$want' missing"
done

echo "== second disk with its own ESP, osboot started from it =="
dd if=/dev/zero of="$D/other.img" bs=1M count=40 status=none
mkfs.vfat -F 32 -n WINESP "$D/other.img" > /dev/null
mmd -i "$D/other.img" ::/EFI ::/EFI/BOOT ::/EFI/Microsoft
mcopy -i "$D/other.img" "$D/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
export OSB_QEMU_EXTRA="-drive file=$D/other.img,format=raw,if=none,id=other -device ide-hd,drive=other,bus=ide.0,bootindex=0"
osb_start "$D" twodisk "$D/stick.img" q35 ehci
osb_wait_text "$D" twodisk "$LOGIN" 120 && ok "other volume found: login reached" || bad "other volume: login not reached"
grep -aq "osboot: start " "$D/twodisk.txt" && ok "other volume: osboot started the kernel from the stick" || bad "other volume: kernel not started"
osb_stop "$D" twodisk

echo "== counter-proof: old osboot on the same two disks =="
# Pinned to the commit before the volume fallback (dab9dfa31); origin/main already has the fix, so it cannot serve as counter-proof.
git worktree add --detach "$D/oldsrc" "${OLD_REF:-b11014370}" > /dev/null 2>&1
bash tools/bootloader/build.sh "$D/old.efi" "$D/oldsrc" > /dev/null 2>&1 || bad "old osboot build failed"
mcopy -i "$D/other.img" -o "$D/old.efi" ::/EFI/BOOT/BOOTX64.EFI
osb_start "$D" oldtwo "$D/stick.img" q35 ehci
osb_wait_text "$D" oldtwo "returning to firmware" 120 && ok "old osboot: gives up on the disk without a config" || bad "old osboot: did not fail"
grep -aq "$LOGIN" "$D/oldtwo.txt" && bad "old osboot: reached login" || ok "old osboot: no login"
osb_stop "$D" oldtwo
unset OSB_QEMU_EXTRA

echo "ROBUST: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
