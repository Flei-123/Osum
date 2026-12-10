#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: osboot registers Boot#### "OrientOS" once (never from a USB stick) and chainloads Windows.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/summary.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootentry/lib.sh
summary_begin BOOTENTRY
trap summary_guard EXIT
BASE_REF=${BASE_REF:-e9f7078ea}
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$BE_CODE" ] && [ -f "$BE_VARS" ] || { echo "BOOTENTRY: OVMF firmware missing"; exit 1; }
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
KERNEL_UP="FAKE KERNEL UP"
WIN_UP="FAKE BOOTMGFW STARTED"

bash tools/bootloader/build.sh "$D/NEW.EFI" > "$D/build.txt" 2>&1 || { cat "$D/build.txt"; exit 1; }
mkdir "$D/base"
git archive "$BASE_REF" boot | tar -x -C "$D/base"
bash tools/bootloader/build.sh "$D/OLD.EFI" "$D/base" > "$D/old-build.txt" 2>&1 || { tail -3 "$D/old-build.txt"; exit 1; }
rm -rf "$D/base"
be_build_fakes "$D" || { echo "BOOTENTRY: fake images failed to build"; exit 1; }
be_orientos_esp "$D/new.base" "$D/NEW.EFI"
be_orientos_esp "$D/old.base" "$D/OLD.EFI"
be_disk "$D/win.img" && be_add_windows "$D/win.img"

# boot_case <name> <efi-base> <vars> <bus> <want> [windows disk]: plain boot, no keys.
boot_case() {
    cp "$D/$2" "$D/$1.img"
    be_start "$D" "$1" "$3" "$4" "${6:-}"
    be_wait "$D/$1.txt" "$5" 120
    be_stop "$D" "$1"
}

echo "== first boot from the internal ESP registers the entry =="
cp "$BE_VARS" "$D/disk.vars"
boot_case first new.base "$D/disk.vars" nvme "$KERNEL_UP"
grep -aq "$KERNEL_UP" "$D/first.txt" && ok "first: kernel started" || bad "first: kernel not started"
grep -aq "osboot: boot entry Boot[0-9A-F]* registered" "$D/first.txt" && ok "first: osboot reports registered" || bad "first: no 'registered' line"
[ "$(be_count_orientos "$D/disk.vars")" = 1 ] && ok "first: exactly one OrientOS option" || bad "first: $(be_count_orientos "$D/disk.vars") OrientOS options"
be_vars "$D/disk.vars" | grep -q 'desc=OrientOS file=\\EFI\\osum\\BOOTX64.EFI hd=1' && ok "first: option = HD + \\EFI\\osum\\BOOTX64.EFI" || bad "first: option path wrong: $(be_vars "$D/disk.vars" | grep OrientOS)"
be_first_is_orientos "$D/disk.vars" && ok "first: OrientOS leads BootOrder" || bad "first: BootOrder $(be_vars "$D/disk.vars" | head -1)"

echo "== second boot through the new entry only (fallback loader removed) =="
cp "$D/new.base" "$D/nofb.base"
mdel -i "$D/nofb.base@@$BE_PART_OFF" ::EFI/BOOT/BOOTX64.EFI
boot_case second nofb.base "$D/disk.vars" nvme "$KERNEL_UP"
grep -aq "$KERNEL_UP" "$D/second.txt" && ok "second: firmware started osboot via Boot####" || bad "second: kernel not started without fallback"
grep -aq "osboot: boot entry Boot[0-9A-F]* present" "$D/second.txt" && ok "second: osboot reports present" || bad "second: no 'present' line"
grep -aq "registered" "$D/second.txt" && bad "second: wrote a new entry" || ok "second: no NVRAM write"
[ "$(be_count_orientos "$D/disk.vars")" = 1 ] && ok "second: still exactly one OrientOS option" || bad "second: duplicate ($(be_count_orientos "$D/disk.vars"))"
be_first_is_orientos "$D/disk.vars" && ok "second: OrientOS still leads BootOrder" || bad "second: BootOrder $(be_vars "$D/disk.vars" | head -1)"

echo "== live stick (USB) registers nothing =="
cp "$BE_VARS" "$D/usb.vars"
boot_case live new.base "$D/usb.vars" usb "$KERNEL_UP"
grep -aq "$KERNEL_UP" "$D/live.txt" && ok "live: kernel started" || bad "live: kernel not started"
[ "$(be_count_orientos "$D/usb.vars")" = 0 ] && ok "live: no OrientOS option" || bad "live: OrientOS option written from USB"
grep -aq "osboot: boot entry" "$D/live.txt" && bad "live: boot entry code ran" || ok "live: boot entry code skipped"

# menu_case <name> <efi-base> <windows disk or ''> <keys...>: waits for the menu, then types keys.
menu_case() {
    local name=$1 base=$2 win=$3; shift 3
    cp "$D/$base" "$D/$name.img"
    cp "$BE_VARS" "$D/$name.vars"
    be_start "$D" "$name" "$D/$name.vars" nvme "$win"
    be_wait "$D/$name.txt" "Windows\\|$KERNEL_UP" 120
    local k
    for k in "$@"; do be_key "$D" "$name" "$k"; done
    be_wait "$D/$name.txt" "$KERNEL_UP\|$WIN_UP" 20
    be_stop "$D" "$name"
    rm -f "$D/$name.vars"
}

echo "== Windows on a second disk: default stays OrientOS after the timeout =="
cp "$D/win.img" "$D/win-a.img"
menu_case wintimeout new.base "$D/win-a.img"
grep -aq "Windows" "$D/wintimeout.txt" && ok "timeout: menu lists Windows" || bad "timeout: no Windows entry"
grep -aq "$KERNEL_UP" "$D/wintimeout.txt" && ok "timeout: OrientOS booted by default" || bad "timeout: OrientOS not booted"
grep -aq "$WIN_UP" "$D/wintimeout.txt" && bad "timeout: Windows started without a key" || ok "timeout: Windows not started"

echo "== Windows on a second disk: Down + Enter chainloads bootmgfw.efi =="
menu_case winpick new.base "$D/win-a.img" down ret
grep -aq "$WIN_UP" "$D/winpick.txt" && ok "pick: fake bootmgfw started" || bad "pick: fake bootmgfw not started"
grep -aq "$KERNEL_UP" "$D/winpick.txt" && bad "pick: OrientOS booted instead" || ok "pick: OrientOS not booted"

echo "== Windows on the same ESP =="
cp "$D/new.base" "$D/same.base"
be_add_windows "$D/same.base"
menu_case winsame same.base "" down ret
grep -aq "$WIN_UP" "$D/winsame.txt" && ok "same ESP: fake bootmgfw started" || bad "same ESP: fake bootmgfw not started"

echo "== counter-proof: old osboot =="
cp "$BE_VARS" "$D/old.vars"
boot_case old old.base "$D/old.vars" nvme "$KERNEL_UP"
grep -aq "$KERNEL_UP" "$D/old.txt" && ok "old: kernel started" || bad "old: kernel not started"
[ "$(be_count_orientos "$D/old.vars")" = 0 ] && ok "old: no OrientOS option (check detects the feature)" || bad "old: OrientOS option present"
menu_case oldwin old.base "$D/win-a.img" down ret
grep -aq "$WIN_UP" "$D/oldwin.txt" && bad "old: Windows started" || ok "old: no Windows chainload (check detects the feature)"

summary_emit "$pass" "$fail" 22
