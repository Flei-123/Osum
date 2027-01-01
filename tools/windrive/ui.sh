#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/windrive/ui.sh -- the Explorer shows the internal Windows drives: desktop with the test disk of mkdisk.sh.
#
#   /root/jarvis/bin/heavy bash tools/windrive/ui.sh [workdir]
#
# The desktop of the design harness runs as root (no account password asked; the password paths are run.sh's).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$PWD/lib"
if [ -n "${1:-}" ]; then W=$1; mkdir -p "$W"; else W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fi

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }

[ -f "$W/disk.img" ] || bash tools/windrive/mkdisk.sh "$W" || { echo "WINDRIVE-UI: skipped"; exit 0; }
before=$(sha256sum "$W/disk.img" | cut -d' ' -f1)

# places 10 and 11 are the two drives: the root drive is 9
cat > "$W/script.txt" <<'DREH'
warteauf explorer: ready || 600
warteauf explorer: drive i=11 || 200
settle 18
foto places
klickauf fplace10
warteauf explorer: cd /medien/win0 || 120
settle 18
foto windows
taste ret
settle 12
foto readonly
klickauf fplace11
settle 24
foto locked
DREH
# the product image has /dev (devfs) and /medien; the design harness only makes them when asked
EH_MKFS_EXTRA="/dev/ /medien/" EH_QEMU_EXTRA="-drive file=$W/disk.img,format=raw,if=ide,index=1" bash tools/design/eh6.sh "$W/ui" accel=kvm \
    res=1920x1080 lang=de halt=400 tafel=nein "progs=desktop taskbar explorer launcher sh winvol" "extra=vfs nostart wigapp=/bin/explorer" \
    "drehbuch=$W/script.txt" > "$W/ui.log" 2>&1
S="$W/ui/serial.txt"

hat "$S" "explorer: drive i=[0-9]+ bl=209715200 .* lbl=Windows" "the NTFS volume is a drive before it is mounted"
hat "$S" "explorer: drive i=[0-9]+ bl=104857600 .* lbl=.*TOP-" "the BitLocker volume is listed with its name"
hat "$S" "explorer: cd /medien/win0 n=1[0-9]" "a click mounts the drive and lists its root"
hat "$S" "explorer: drive i=[0-9]+ .* ro=1 lbl=Windows" "the mounted drive is read only and keeps its name"
[ "$(sha256sum "$W/disk.img" | cut -d' ' -f1)" = "$before" ] && ok "the disk is unchanged" || bad "the disk changed"
echo "WINDRIVE-UI: $pass ok, $fail failed"
[ "$fail" = 0 ]
