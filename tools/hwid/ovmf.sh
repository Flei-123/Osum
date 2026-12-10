#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: /proc/hwid reads SMBIOS on pure UEFI (OVMF, no F-segment table). osboot copies the entry
# point + structure table below 1 GiB and passes ` smbios=<hex>`; counter-proof = osboot without it.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/summary.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootentry/lib.sh
summary_begin HWIDOVMF
BASE_REF=${BASE_REF:-6eb33a8bd}
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$BE_CODE" ] && [ -f "$BE_VARS" ] || { echo "HWIDOVMF: OVMF firmware missing"; exit 1; }
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
SM_MANUF=GateCorp; SM_PRODUCT=GateBox-9; SM_SERIAL=SN-7351-OVMF
SM_UUID=11223344-5566-7788-99aa-bbccddeeff00
WORDS="hwid nokbd nosched noproc nofs noring3"

KERNEL=${KERNEL:-}
if [ -z "$KERNEL" ]; then
    ./tools/build-kernel.sh "$D/osum.mb" > /dev/null || { echo "HWIDOVMF: kernel build failed"; exit 1; }
    KERNEL=$D/osum.mb
fi
bash tools/bootloader/build.sh "$D/NEW.EFI" > "$D/build.txt" 2>&1 || { cat "$D/build.txt"; exit 1; }
mkdir "$D/base"
git archive "$BASE_REF" boot | tar -x -C "$D/base"
bash tools/bootloader/build.sh "$D/OLD.EFI" "$D/base" > "$D/old-build.txt" 2>&1 || { tail -3 "$D/old-build.txt"; exit 1; }

# esp <name> <efi>: one ESP with the loader at the removable-media path and the kernel at the root.
esp() {
    be_disk "$D/$1.img"
    mmd -i "$D/$1.img@@$BE_PART_OFF" ::EFI ::EFI/BOOT
    mcopy -i "$D/$1.img@@$BE_PART_OFF" "$2" ::EFI/BOOT/BOOTX64.EFI
    mcopy -i "$D/$1.img@@$BE_PART_OFF" "$KERNEL" ::osum.mb
    printf 'keywait 0\nentry SmbiosGate\nkernel /osum.mb\ncmdline %s\n' "$WORDS" > "$D/$1.cfg"
    mcopy -i "$D/$1.img@@$BE_PART_OFF" "$D/$1.cfg" ::osboot.cfg
}

# boot <name>: OVMF with a QEMU-supplied SMBIOS identity; waits for the hwid report.
boot() {
    cp "$BE_VARS" "$D/$1.vars"
    timeout 120 qemu-system-x86_64 "${BE_KVM[@]}" -machine q35 -m 1024 -net none \
        -smbios "type=1,manufacturer=$SM_MANUF,product=$SM_PRODUCT,serial=$SM_SERIAL,uuid=$SM_UUID" \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$BE_CODE" \
        -drive "if=pflash,format=raw,unit=1,file=$D/$1.vars" \
        -drive "file=$D/$1.img,format=raw,if=none,id=esp" -device "nvme,drive=esp,serial=hwidgate" \
        -serial "file:$D/$1.txt" -display none -no-reboot -pidfile "$D/$1.pid" &
    local i=0
    while [ $i -lt 400 ]; do
        grep -aq "^hwid: ok=" "$D/$1.txt" 2>/dev/null && break
        sleep 0.2; i=$((i + 1))
    done
    kill "$(cat "$D/$1.pid" 2>/dev/null)" 2>/dev/null; wait 2>/dev/null
}

field() { grep -a "^hwid: $2=" "$D/$1.txt" | tail -1 | sed "s/^hwid: $2=//" | tr -d '\r'; }
check() { # name expected got
    [ "$3" = "$2" ] && ok "$1 ($3)" || bad "$1: expected <$2>, got <$3>"
}

esp new "$D/NEW.EFI"
esp old "$D/OLD.EFI"
boot new
check "new osboot: SMBIOS read" 1 "$(field new ok)"
check "new osboot: system manufacturer" "$SM_MANUF" "$(field new sys_man)"
check "new osboot: system product" "$SM_PRODUCT" "$(field new sys_prod)"
check "new osboot: system serial" "$SM_SERIAL" "$(field new sys_ser)"
check "new osboot: UUID present" 1 "$(field new uuid_ok)"
grep -aq "EXCEPTION\|kernel halted\|panic:" "$D/new.txt" && bad "new osboot: fault line" || ok "new osboot: no fault line"
boot old
check "old osboot (counter-proof): no SMBIOS on pure UEFI" 0 "$(field old ok)"
check "old osboot (counter-proof): system serial empty" "(empty)" "$(field old sys_ser)"
summary_emit "$pass" "$fail" 8
