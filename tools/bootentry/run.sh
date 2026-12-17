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
# Last osboot that registered only itself (no stick registration, no "installed" menu entry).
STICK_BASE_REF=${STICK_BASE_REF:-cab6d0875}
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$BE_CODE" ] && [ -f "$BE_VARS" ] || { echo "BOOTENTRY: OVMF firmware missing"; exit 1; }
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
KERNEL_UP="FAKE KERNEL UP"
WIN_UP="FAKE BOOTMGFW STARTED"

# build_old <ref> <out.efi>: osboot from an older tree for the counter-proofs.
build_old() {
    mkdir "$D/base"
    git archive "$1" boot | tar -x -C "$D/base"
    bash tools/bootloader/build.sh "$2" "$D/base" > "$D/old-build.txt" 2>&1 || { tail -3 "$D/old-build.txt"; exit 1; }
    rm -rf "$D/base"
}

bash tools/bootloader/build.sh "$D/NEW.EFI" > "$D/build.txt" 2>&1 || { cat "$D/build.txt"; exit 1; }
build_old "$BASE_REF" "$D/OLD.EFI"
build_old "$STICK_BASE_REF" "$D/OLDSTICK.EFI"
be_build_fakes "$D" || { echo "BOOTENTRY: fake images failed to build"; exit 1; }
be_orientos_esp "$D/new.base" "$D/NEW.EFI"
be_orientos_esp "$D/old.base" "$D/OLD.EFI"
be_stick_esp "$D/stick.base" "$D/NEW.EFI"
be_stick_esp "$D/oldstick.base" "$D/OLDSTICK.EFI"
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

# The internal install has no \EFI\BOOT fallback (Surface: that slot belongs to GRUB/Windows),
# so the firmware can only reach its osboot through a Boot#### entry.
INSTALLED="FAKE KERNEL UP .*bootentrygate"
LIVE="FAKE KERNEL UP .*livestick"
MENU_TITLE="Start installed OrientOS"

echo "== live stick finds the internal install and registers it =="
cp "$BE_VARS" "$D/stick.vars"
cp "$D/nofb.base" "$D/inst.img"
boot_case stickfirst stick.base "$D/stick.vars" usb "$KERNEL_UP" "$D/inst.img"
grep -aq "$LIVE" "$D/stickfirst.txt" && ok "stick: live entry booted by default" || bad "stick: live kernel not started"
grep -aq "$MENU_TITLE" "$D/stickfirst.txt" && ok "stick: menu offers '$MENU_TITLE'" || bad "stick: no '$MENU_TITLE' entry"
grep -aq "osboot: boot entry Boot[0-9A-F]* registered" "$D/stickfirst.txt" && ok "stick: osboot reports registered" || bad "stick: no 'registered' line"
[ "$(be_count_orientos "$D/stick.vars")" = 1 ] && ok "stick: exactly one OrientOS option" || bad "stick: $(be_count_orientos "$D/stick.vars") OrientOS options"
be_vars "$D/stick.vars" | grep -q 'desc=OrientOS file=\\EFI\\osum\\BOOTX64.EFI hd=1' && ok "stick: option = internal HD + \\EFI\\osum\\BOOTX64.EFI" || bad "stick: option path wrong: $(be_vars "$D/stick.vars" | grep OrientOS)"
be_first_is_orientos "$D/stick.vars" && ok "stick: OrientOS leads BootOrder" || bad "stick: BootOrder $(be_vars "$D/stick.vars" | head -1)"

echo "== second stick boot: present, no duplicate =="
boot_case sticksecond stick.base "$D/stick.vars" usb "$KERNEL_UP" "$D/inst.img"
grep -aq "$LIVE" "$D/sticksecond.txt" && ok "stick again: live entry booted" || bad "stick again: live kernel not started"
grep -aq "osboot: boot entry Boot[0-9A-F]* present" "$D/sticksecond.txt" && ok "stick again: osboot reports present" || bad "stick again: no 'present' line"
grep -aq "registered" "$D/sticksecond.txt" && bad "stick again: wrote a new entry" || ok "stick again: no NVRAM write"
[ "$(be_count_orientos "$D/stick.vars")" = 1 ] && ok "stick again: still exactly one OrientOS option" || bad "stick again: duplicate ($(be_count_orientos "$D/stick.vars"))"

echo "== stick removed: firmware boots the install through the new entry =="
boot_case instonly inst.img "$D/stick.vars" nvme "$KERNEL_UP"
grep -aq "$INSTALLED" "$D/instonly.txt" && ok "install: started via Boot#### (no fallback loader)" || bad "install: not reachable without the stick"

echo "== stick without an install registers nothing =="
cp "$BE_VARS" "$D/bare.vars"
boot_case stickbare stick.base "$D/bare.vars" usb "$KERNEL_UP"
grep -aq "$LIVE" "$D/stickbare.txt" && ok "bare stick: live entry booted" || bad "bare stick: live kernel not started"
[ "$(be_count_orientos "$D/bare.vars")" = 0 ] && ok "bare stick: no OrientOS option" || bad "bare stick: OrientOS option written"
grep -aq "osboot: boot entry" "$D/stickbare.txt" && bad "bare stick: boot entry code ran" || ok "bare stick: boot entry code skipped"
grep -aq "$MENU_TITLE" "$D/stickbare.txt" && bad "bare stick: '$MENU_TITLE' offered" || ok "bare stick: no '$MENU_TITLE' entry"

# menu_case <name> <efi-base> <bus> <extra disk or ''> <keys...>: waits for the menu, then types keys.
menu_case() {
    local name=$1 base=$2 bus=$3 extra=$4; shift 4
    cp "$D/$base" "$D/$name.img"
    cp "$BE_VARS" "$D/$name.vars"
    be_start "$D" "$name" "$D/$name.vars" "$bus" "$extra"
    be_wait "$D/$name.txt" "Windows\\|$MENU_TITLE\\|$KERNEL_UP" 120
    local k
    for k in "$@"; do be_key "$D" "$name" "$k"; done
    be_wait "$D/$name.txt" "$KERNEL_UP\|$WIN_UP" 20
    be_stop "$D" "$name"
    rm -f "$D/$name.vars"
}

echo "== Windows on a second disk: default stays OrientOS after the timeout =="
cp "$D/win.img" "$D/win-a.img"
menu_case wintimeout new.base nvme "$D/win-a.img"
grep -aq "Windows" "$D/wintimeout.txt" && ok "timeout: menu lists Windows" || bad "timeout: no Windows entry"
grep -aq "$KERNEL_UP" "$D/wintimeout.txt" && ok "timeout: OrientOS booted by default" || bad "timeout: OrientOS not booted"
grep -aq "$WIN_UP" "$D/wintimeout.txt" && bad "timeout: Windows started without a key" || ok "timeout: Windows not started"

echo "== Windows on a second disk: Down + Enter chainloads bootmgfw.efi =="
menu_case winpick new.base nvme "$D/win-a.img" down ret
grep -aq "$WIN_UP" "$D/winpick.txt" && ok "pick: fake bootmgfw started" || bad "pick: fake bootmgfw not started"
grep -aq "$KERNEL_UP" "$D/winpick.txt" && bad "pick: OrientOS booted instead" || ok "pick: OrientOS not booted"

echo "== Windows on the same ESP =="
cp "$D/new.base" "$D/same.base"
be_add_windows "$D/same.base"
menu_case winsame same.base nvme "" down ret
grep -aq "$WIN_UP" "$D/winsame.txt" && ok "same ESP: fake bootmgfw started" || bad "same ESP: fake bootmgfw not started"

echo "== live menu: '$MENU_TITLE' chainloads the internal osboot =="
cp "$D/nofb.base" "$D/inst-b.img"
menu_case stickpick stick.base usb "$D/inst-b.img" down ret
grep -aq "osboot: chainload /EFI/osum/BOOTX64.EFI" "$D/stickpick.txt" && ok "pick: chainloaded \\EFI\\osum\\BOOTX64.EFI" || bad "pick: no chainload line"
grep -aq "$INSTALLED" "$D/stickpick.txt" && ok "pick: installed config booted (not the stick's)" || bad "pick: installed kernel not started"
grep -aq "$LIVE" "$D/stickpick.txt" && bad "pick: live entry booted instead" || ok "pick: live entry not booted"

echo "== counter-proof: old osboot =="
cp "$BE_VARS" "$D/old.vars"
boot_case old old.base "$D/old.vars" nvme "$KERNEL_UP"
grep -aq "$KERNEL_UP" "$D/old.txt" && ok "old: kernel started" || bad "old: kernel not started"
[ "$(be_count_orientos "$D/old.vars")" = 0 ] && ok "old: no OrientOS option (check detects the feature)" || bad "old: OrientOS option present"
menu_case oldwin old.base nvme "$D/win-a.img" down ret
grep -aq "$WIN_UP" "$D/oldwin.txt" && bad "old: Windows started" || ok "old: no Windows chainload (check detects the feature)"

cp "$BE_VARS" "$D/oldstick.vars"
cp "$D/nofb.base" "$D/inst-c.img"
boot_case oldstick oldstick.base "$D/oldstick.vars" usb "$KERNEL_UP" "$D/inst-c.img"
grep -aq "$LIVE" "$D/oldstick.txt" && ok "old stick: live entry booted" || bad "old stick: live kernel not started"
[ "$(be_count_orientos "$D/oldstick.vars")" = 0 ] && ok "old stick: no OrientOS option (check detects the feature)" || bad "old stick: OrientOS option present"
grep -aq "$MENU_TITLE" "$D/oldstick.txt" && bad "old stick: '$MENU_TITLE' offered" || ok "old stick: no '$MENU_TITLE' entry (check detects the feature)"

echo "== forced menu timeout: 2 s after a clean boot, 5 s when a trial is armed or counted =="
# Source-level check: the QEMU run cannot time the countdown reliably (the menu has no countdown text).
grep -q '^const CLEAN_MENU_TIMEOUT_S: u64 = 2$' boot/uefi/winboot.fi && ok "clean boot: forced menu waits 2 s" || bad "clean boot: menu timeout is not 2 s"
grep -q '^const MENU_TIMEOUT_S: u64 = 5$' boot/uefi/winboot.fi && ok "trial/counted boot: forced menu waits 5 s" || bad "trial boot: menu timeout is not 5 s"

summary_emit "$pass" "$fail" 45
