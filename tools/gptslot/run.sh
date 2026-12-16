#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gptslot/run.sh -- GPT whose slot 1 holds an empty NTFS partition at the END of the disk (Surface finding,
# 10.12.): the installer must not offer that area as free space, and the "No." column / serial part lines must
# name the GPT slot (ESP in slot 5 shows as 5, not as list index 1..4).
# Counter-proof: the same disk with slot 1 deleted shows the gap as free space and no part line for slot 1.
# Run under heavy: /root/jarvis/bin/heavy bash tools/gptslot/run.sh   (BAU=<usbimg build dir> reuses a build)
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1
. tools/lib/qemu.sh
for t in sgdisk mkntfs mkfs.vfat python3 sha256sum; do
    command -v "$t" >/dev/null 2>&1 || { echo "GPTSLOT: $t missing"; exit 1; }
done
OUT=$(mktemp -d); QP=""
trap 'summary_guard; kill $QP 2>/dev/null; rm -rf "$OUT"' EXIT
. tools/lib/summary.sh; summary_begin GPTSLOT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
ESP_START=2048

view() {
    local disk=$1 ser=$2
    : > "$ser"
    timeout 600 $QEMU_X86 -m 512 -kernel "$BAU/osum.mb" -initrd "$BAU/root.img" \
        -append "modfs osum vfs gfx wm wig wmdauer nosched noproc nofs lang=de uiscale=1 wigapp=/bin/installer,beside" \
        -serial "file:$ser" -display none -no-reboot \
        -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$disk,format=raw,if=ide,index=0" > "$ser.qemu" 2>&1 &
    QP=$!
    local i=0
    while [ $i -lt 480 ]; do
        tr -d '\000' < "$ser" 2>/dev/null | grep -aq '^installer: view esp=' && break
        kill -0 "$QP" 2>/dev/null || break
        sleep 0.5; i=$((i + 1))
    done
    sleep 1
    kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=""
}
field() { tr -d '\000' < "$1" | grep -a "^installer: view $2=" | tail -n 1 | sed "s/^installer: view $2=//"; }
# Serial line per listed partition: "installer: part <No.> <first lba> <last lba> <type>".
has_slot() { tr -d '\000' < "$1" | grep -aq "^installer: part $2 "; }
has_part() { tr -d '\000' < "$1" | grep -aq "^installer: part $2 $3 "; }

# Laptop layout with 40 MiB behind Recovery; the ESP moves to slot 5 and slot 1 becomes an empty NTFS that
# fills the space behind Recovery, like a volume Windows created in the area the installer would use.
make_back_disk() {
    local d=$1 first last
    mkdir -p "$d"
    bash tools/gptview/mkdisk.sh "$d" 40 || return 1
    sgdisk -r 1:5 "$d/disk.img" >/dev/null 2>&1 || return 1
    first=$(sgdisk -F "$d/disk.img" 2>/dev/null | tail -n 1)
    last=$(sgdisk -E "$d/disk.img" 2>/dev/null | tail -n 1)
    sgdisk -n "1:$first:$last" -t 1:0700 -c 1:"Basic data partition" "$d/disk.img" >/dev/null 2>&1 || return 1
    dd if=/dev/zero of="$d/ntfs.part" bs=512 count=$((last - first + 1)) status=none
    mkntfs -Q -F -q -p "$first" "$d/ntfs.part" >/dev/null 2>&1 || return 1
    dd if="$d/ntfs.part" of="$d/disk.img" bs=512 seek="$first" conv=notrunc status=none
    rm -f "$d/ntfs.part"
    echo "$first" > "$d/back.start"
    sgdisk -v "$d/disk.img" | grep -q 'No problems found'
}

BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$OUT/bau"; mkdir -p "$BAU"
    bash tools/usbimg/build.sh "$BAU" > "$OUT/bau.log" 2>&1 || { echo "build failed"; tail -n 5 "$OUT/bau.log"; exit 1; }
fi
[ -f "$BAU/osum.mb" ] && ok "image built" || { bad "image"; summary_emit "$pass" "$fail"; exit 1; }

echo "== 1. slot 1 = empty NTFS at the end of the disk =="
make_back_disk "$OUT/b" && ok "disk: slot 1 NTFS behind Recovery, ESP in slot 5" || { bad "disk"; summary_emit "$pass" "$fail"; exit 1; }
BACK=$(cat "$OUT/b/back.start")
sgdisk -p "$OUT/b/disk.img" | awk '/^ +[0-9]+ /{print "        slot",$1,$2,$3,$7}'
sum=$(sha256sum < "$OUT/b/disk.img" | cut -d' ' -f1)
cp "$OUT/b/disk.img" "$OUT/del.img"
view "$OUT/b/disk.img" "$OUT/s1.txt"
rows=$(field "$OUT/s1.txt" rows); free=$(field "$OUT/s1.txt" free); beside=$(field "$OUT/s1.txt" beside); esp=$(field "$OUT/s1.txt" esp)
tr -d '\000' < "$OUT/s1.txt" | grep -a '^installer: part ' | sed 's/^/        /'
printf '        rows=%s beside=%s\n        free=%s\n        esp=%s\n' "$rows" "$beside" "$free" "$esp"
[ "$rows" = 5 ] && ok "5 partitions listed" || bad "rows=$rows"
case "$free" in "Kein ausreichend freier Platz auf dieser Platte."*) ok "area of slot 1 is not offered as free space" ;; *) bad "free line: $free" ;; esac
# beside: 0 = off, 1 = direct route into a free gap, 2 = only after shrinking the Windows NTFS.
[ "$beside" != 1 ] && ok "no direct free-gap route (beside=$beside)" || bad "beside=1: free gap offered"
has_part "$OUT/s1.txt" 1 "$BACK" && ok "part line names slot 1 at the end of the disk" || bad "no part line 1 at $BACK"
has_part "$OUT/s1.txt" 5 "$ESP_START" && ok "ESP listed as No. 5 (GPT slot, not list index)" || bad "ESP not listed as slot 5"
case "$esp" in "Vorhandene EFI-Partition wird mitbenutzt: 5 "*) ok "ESP line names slot 5" ;; *) bad "ESP line: $esp" ;; esac
[ "$(sha256sum < "$OUT/b/disk.img" | cut -d' ' -f1)" = "$sum" ] && ok "disk byte-identical after viewing" || bad "disk changed while viewing"

echo "== 2. counter-proof: slot 1 deleted, the area is free again =="
sgdisk -d 1 "$OUT/del.img" >/dev/null 2>&1 && ok "slot 1 deleted" || bad "sgdisk -d 1"
view "$OUT/del.img" "$OUT/s2.txt"
rows=$(field "$OUT/s2.txt" rows); free=$(field "$OUT/s2.txt" free); beside=$(field "$OUT/s2.txt" beside)
printf '        rows=%s beside=%s\n        free=%s\n' "$rows" "$beside" "$free"
[ "$rows" = 4 ] && ok "counter-proof: 4 partitions listed" || bad "counter-proof rows=$rows"
case "$free" in "Freier Platz:"*) ok "counter-proof: free space shown" ;; *) bad "counter-proof free line: $free" ;; esac
[ "$beside" = 1 ] && ok "counter-proof: beside enabled" || bad "counter-proof beside=$beside"
has_slot "$OUT/s2.txt" 1 && bad "counter-proof: part line 1 for an empty slot" || ok "counter-proof: no part line for the empty slot 1"
has_part "$OUT/s2.txt" 5 "$ESP_START" && ok "counter-proof: ESP still No. 5 with slot 1 empty" || bad "counter-proof: ESP not slot 5"

summary_emit "$pass" "$fail"
[ "$fail" = 0 ]
