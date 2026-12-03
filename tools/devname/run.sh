#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [BAU=<dir from tools/usbimg/build.sh>] bash tools/devname/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1
. tools/lib/qemu.sh
. tools/bootloader/lib.sh
OUT=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
NAME=GATE-PC-7
echo "== 0. live name rule (host)"
. tools/lib/firnenv.sh
if FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/devname/host.fi -o "$OUT/host" > "$OUT/host.build" 2>&1; then
    "$OUT/host" > "$OUT/host.out"; hrc=$?
    sed 's/^/    /' "$OUT/host.out"
    [ "$hrc" -eq 0 ] && ok "live name rule host checks" || bad "live name rule host checks"
else
    bad "live name host build"; grep -v '^warning' "$OUT/host.build" | head -5
fi
BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$OUT/bau"
    BOOT_KERNEL_COPY=1 IMAGE_PROFILE=personal JARVIS_CONF=assets/jarvis/permissions-hp.conf bash tools/usbimg/build.sh "$BAU" > "$OUT/bau.log" 2>&1 \
        || { echo "DEVNAME: build failed"; tail -5 "$OUT/bau.log"; exit 1; }
fi
STICK=$(ls "$BAU"/*usb*.img | head -1)
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

live_boot() {
    local tag=$1 serial=$2
    cp "$STICK" "$OUT/live-$tag.img"
    $QEMU_X86 "${KVM[@]}" -smp 2 -m 1024 -smbios "type=1,manufacturer=Gate,product=Stick,serial=$serial,uuid=0a1b2c3d-0000-4000-8000-$(printf '%012d' "$(printf '%s' "$serial" | cksum | cut -d' ' -f1)")" \
        -drive "if=none,id=stick,file=$OUT/live-$tag.img,format=raw" -device ide-hd,drive=stick,bus=ide.0,bootindex=0 \
        -netdev user,id=n0 -device e1000,netdev=n0 -serial "file:$OUT/live-$tag.txt" -display none -no-reboot > /dev/null 2>&1 &
}

wait_line() {
    local file=$1 pattern=$2 limit=$3 t=0
    while [ "$t" -lt "$limit" ]; do
        grep -qaE "$pattern" "$file" 2>/dev/null && return 0
        sleep 1; t=$((t + 1))
    done
    return 1
}

live_name() { grep -aoE '^jarvisd: device name [A-Za-z0-9-]+' "$OUT/live-$1.txt" | head -1 | awk '{print $4}'; }

echo "== 1. live stick reports LIVE-<vendor>-<model>-<hw4>"
live_boot a1 SERIAL-AAA1; live_boot b2 SERIAL-BBB2; live_boot a3 SERIAL-AAA1
wait_line "$OUT/live-a1.txt" "^jarvisd: device name " 600
for t in b2 a3; do wait_line "$OUT/live-$t.txt" "^jarvisd: device name " 120; done
NA1=$(live_name a1); NB2=$(live_name b2); NA3=$(live_name a3)
echo "        names: $NA1 $NB2 $NA3"
echo "$NA1" | grep -qE '^LIVE-Gate-Stick-[0-9a-f]{4}$' && ok "live name has the form LIVE-Gate-Stick-<4 hex>" || bad "live name malformed: '$NA1'"
[ -n "$NA1" ] && [ "$NA1" = "$NA3" ] && ok "same hardware, same name" || bad "name not stable"
[ -n "$NA1" ] && [ "$NA1" != "$NB2" ] && ok "other hardware, other name" || bad "name not hardware dependent"
kill $(jobs -p) 2>/dev/null; wait 2>/dev/null

echo "== 2. foreign disk (ESP + full NTFS), install beside with typed name"
bash tools/devname/disk.sh "$OUT/disk" > "$OUT/disk.log" 2>&1 && ok "foreign disk built" || { bad "foreign disk"; tail -3 "$OUT/disk.log"; }
install_to() {
    local img=$1 ser=$2; shift 2
    local extra=$*
    timeout 2400 $QEMU_X86 -m 512 -kernel "$BAU/osum.mb" -initrd "$BAU/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=1800 nokbd nosched noproc nofs lang=en uiscale=1 wigapp=/bin/installer,now,beside,account=gate,password=gatepw1$extra" \
        -serial "file:$ser" -display none -no-reboot -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$img,format=raw,if=ide,index=0" > /dev/null 2>&1 &
    local qp=$!
    wait_line "$ser" 'installer: done|installer: ERROR|installer: BESIDE_NO' 2300
    sleep 3; kill "$qp" 2>/dev/null; wait "$qp" 2>/dev/null
    grep -qa 'installer: done' "$ser"
}
cp "$OUT/disk/foreign.img" "$OUT/named.img"
cp "$OUT/disk/foreign.img" "$OUT/unnamed.img"
install_to "$OUT/named.img" "$OUT/named.txt" ",devname=$NAME" && ok "install with typed name finished" || bad "install with name did not finish"
install_to "$OUT/unnamed.img" "$OUT/unnamed.txt" "" && ok "install without typed name finished" || bad "install without name did not finish"

disk_hostname() {
    local img=$1 p start end
    for p in 3 4 5 6; do
        start=$(sgdisk -i "$p" "$img" 2>/dev/null | awk '/First sector/ {print $3}')
        end=$(sgdisk -i "$p" "$img" 2>/dev/null | awk '/Last sector/ {print $3}')
        [ -n "$start" ] || continue
        dd if="$img" of="$OUT/p$p.part" bs=512 skip="$start" count=$((end - start + 1)) status=none 2>/dev/null
        local h
        h=$(bash tools/mkfsfi/mkfs.sh cat "$OUT/p$p.part" /etc/hostname 2>/dev/null | tr -d '\n\r ')
        if [ -n "$h" ]; then
            echo "$h"
            bash tools/mkfsfi/mkfs.sh list "$OUT/p$p.part" 2>/dev/null | grep -q 'jarvis/device.key' && echo "KEYPRESENT" > "$OUT/keypresent.$$"
            rm -f "$OUT/p$p.part"
            return 0
        fi
        rm -f "$OUT/p$p.part"
    done
    return 1
}
named_host_ok() { [ "$(disk_hostname "$1")" = "$NAME" ]; }
named_host_ok "$OUT/named.img" && ok "installed /etc/hostname is '$NAME'" || bad "installed hostname is not '$NAME': '$(disk_hostname "$OUT/named.img")'"
named_host_ok "$OUT/unnamed.img" && bad "counter-check: install without name must not carry '$NAME'" || ok "counter-check: install without typed name does not carry '$NAME' ('$(disk_hostname "$OUT/unnamed.img")')"
ls "$OUT"/keypresent.* > /dev/null 2>&1 && bad "device.key was copied to the target" || ok "no device.key on the installed disk"

echo "== 3. Windows partition intact"
NS=$(sgdisk -i 2 "$OUT/named.img" 2>/dev/null | awk '/First sector/ {print $3}'); NE=$(sgdisk -i 2 "$OUT/named.img" 2>/dev/null | awk '/Last sector/ {print $3}')
dd if="$OUT/named.img" of="$OUT/ntfs-after.part" bs=512 skip="$NS" count=$((NE - NS + 1)) status=none
ntfsfix -n "$OUT/ntfs-after.part" > /dev/null 2>&1 && ok "NTFS clean after the shrink (ntfsfix -n)" || bad "NTFS not clean"
bad_files=0
for f in "$OUT"/disk/files/*; do
    [ "$(ntfscat -f "$OUT/ntfs-after.part" "/$(basename "$f")" 2>/dev/null | sha256sum | cut -d' ' -f1)" = "$(sha256sum < "$f" | cut -d' ' -f1)" ] || bad_files=$((bad_files + 1))
done
[ "$bad_files" = 0 ] && ok "all NTFS file hashes unchanged" || bad "$bad_files NTFS files differ"
NSZ=$(( (NE - NS + 1) ))
[ "$NSZ" -lt 409600 ] && ok "NTFS partition was shrunk ($NSZ < 409600 sectors)" || bad "NTFS partition was not shrunk"
mdir -i "$OUT/named.img@@$((2048 * 512))" ::/EFI/Microsoft/Boot 2>/dev/null | grep -qi bootmgfw && ok "foreign boot manager still in the ESP" || bad "foreign boot file gone"

echo "== 4. restart from the installed disk: the bridge client announces the typed name"
cp "$OUT/named.img" "$OUT/boot.img"; cp "$OSB_VARS" "$OUT/boot.vars"
$QEMU_X86 "${KVM[@]}" -machine q35 -smp 2 -m 1024 \
    -drive "if=pflash,format=raw,readonly=on,file=$OSB_CODE" -drive "if=pflash,format=raw,file=$OUT/boot.vars" \
    -drive "if=none,id=d0,file=$OUT/boot.img,format=raw" -device ide-hd,drive=d0,bus=ide.0,bootindex=0 \
    -netdev user,id=n0 -device e1000,netdev=n0 -serial "file:$OUT/boot.txt" -display none -no-reboot > /dev/null 2>&1 &
wait_line "$OUT/boot.txt" "^jarvisd: device name $NAME\$" 900 && ok "disk boot: jarvisd announces '$NAME'" || { bad "disk boot: no device name line for '$NAME'"; grep -a 'jarvisd: device name' "$OUT/boot.txt" | head -2; }
kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
echo
echo "DEVNAME: $pass passed, $fail failed"
[ "$fail" = 0 ]
