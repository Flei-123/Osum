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

python3 tools/bootloader/mkcfg.py "$D/limine.conf" "$D/esp.cfg" --menu hidden --keywait 300 --logo /osboot.logo --limine-first > /dev/null
grep -q '^limine first$' "$D/esp.cfg" && ok "mkcfg: --limine-first writes the keyword" || bad "mkcfg: keyword missing"
[ "$(grep -c '^entry ' "$D/esp.cfg")" -ge 2 ] && ok "mkcfg: boot entries are in osboot.cfg itself" || bad "mkcfg: no entries in osboot.cfg"
sed 's#^kernel .*#kernel /missing.mb#' "$D/esp.cfg" > "$D/stale.cfg"
grep -v '^limine first$' "$D/stale.cfg" > "$D/stale-nolf.cfg"

boot_case() {
    local name=$1 cfg=$2 label=$3 want=$4
    echo "== $label =="
    osb_with_cfg "$D" "$name" "$cfg"
    [ -n "${5:-}" ] && osb_without_limine "$D" "$name"
    OSB_TAIL=2 osb_boot "$D" "$name" "$D/$name.base" q35 ehci 90 "$want"
    rm -f "$D/$name.base"
    grep -aq "$want" "$D/$name.txt" && ok "$label: '$want'" || bad "$label: '$want' missing"
}

boot_case espcfg "$D/esp.cfg" "stick layout: osboot.cfg with entries + limine first" "$LOGIN"
boot_case limwins "$D/stale.cfg" "limine first: limine.conf beats stale osboot.cfg entries" "$LOGIN"
boot_case stalenolf "$D/stale-nolf.cfg" "counter-proof: without limine first the stale entry wins" "kernel not found: /missing.mb"
boot_case nolimine "$D/esp.cfg" "limine.conf missing: boots from the entries in osboot.cfg" "$LOGIN" nolimine
boot_case nolimstale "$D/stale.cfg" "limine.conf missing and stale entry: error names the kernel" "kernel not found: /missing.mb" nolimine

echo "== both configs missing: diagnostic lines =="
cp "$D/stick.img" "$D/nocfg.base"
mdel -i "$D/nocfg.base@@$OSB_OFF" ::osboot.cfg
osb_without_limine "$D" nocfg
OSB_TAIL=3 osb_boot "$D" nocfg "$D/nocfg.base" q35 ehci 40 "returning to firmware"
rm -f "$D/nocfg.base"
for want in "cannot read /osboot.cfg at open NOT_FOUND" "cannot read /limine.conf at open NOT_FOUND" "volume: OSUMEFI" "device: " "image: "; do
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
git worktree add --detach "$D/oldsrc" "${OLD_REF:-origin/main}" > /dev/null 2>&1
bash tools/bootloader/build.sh "$D/old.efi" "$D/oldsrc" > /dev/null 2>&1 || bad "old osboot build failed"
mcopy -i "$D/other.img" -o "$D/old.efi" ::/EFI/BOOT/BOOTX64.EFI
osb_start "$D" oldtwo "$D/stick.img" q35 ehci
osb_wait_text "$D" oldtwo "returning to firmware" 120 && ok "old osboot: gives up on the disk without a config" || bad "old osboot: did not fail"
grep -aq "$LOGIN" "$D/oldtwo.txt" && bad "old osboot: reached login" || ok "old osboot: no login"
osb_stop "$D" oldtwo
unset OSB_QEMU_EXTRA

echo "ROBUST: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
