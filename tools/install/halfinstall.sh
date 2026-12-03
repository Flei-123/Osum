#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   BAU=<dir with osum.mb + root.img, built with BOOT_KERNEL_COPY=1> bash tools/install/halfinstall.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
BAU=${BAU:?BAU = build dir with osum.mb and root.img}
DISK_MIB=${DISK_MIB:-320}
TINY_ESP_SECTORS=2000
OFS_ENTRY_OFFSET=$((1024 + 128))
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

run_qemu() {
    local name=$1 disk=$2 cmdline=$3 limit=$4 stop=$5 initrd=()
    [ -n "${6:-}" ] && initrd=(-initrd "$BAU/root.img")
    : > "$D/$name.txt"
    qemu-system-x86_64 -machine pc "${KVM[@]}" -m 512 -kernel "$BAU/osum.mb" "${initrd[@]}" \
        -append "$cmdline" -drive "file=$disk,format=raw,if=ide,index=0" \
        -serial "file:$D/$name.txt" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1 &
    local pid=$! waited=0
    while [ "$waited" -lt "$limit" ] && kill -0 "$pid" 2> /dev/null; do
        grep -qa -- "$stop" "$D/$name.txt" && break
        sleep 1; waited=$((waited + 1))
    done
    sleep "${SETTLE_SECS:-3}"
    kill "$pid" 2> /dev/null
    wait "$pid" 2> /dev/null
}

new_disk() { head -c $((DISK_MIB * 1024 * 1024)) /dev/zero > "$1"; }

install_on() {
    local name=$1 disk=$2 args=$3
    run_qemu "$name" "$disk" "osum vfs nokbd nosched noproc nofs noring3 modfs initsh script=install /dev/hda --yes $args;exit" 600 "install: done\\|install: ERROR" initrd
}

boot_from_disk() {
    run_qemu "$1" "$2" "osum vfs nokbd nosched noproc nofs noring3" 120 "osum: mount="
}

ofs_type_byte() {
    python3 -I -c "
import sys
f = open(sys.argv[1], 'rb'); f.seek(int(sys.argv[2]) + 6); print(f.read(1)[0])" "$1" "$OFS_ENTRY_OFFSET"
}

seal_by_hand() {
    python3 -I - "$1" "$OFS_ENTRY_OFFSET" <<'PY'
import struct, sys, zlib
f = open(sys.argv[1], 'r+b')
entry = int(sys.argv[2])
f.seek(entry + 6); f.write(bytes([0x01]))
f.seek(1024); table = f.read(128 * 128)
f.seek(512); header = bytearray(f.read(92))
struct.pack_into('<I', header, 88, zlib.crc32(table))
struct.pack_into('<I', header, 16, 0)
struct.pack_into('<I', header, 16, zlib.crc32(bytes(header)))
f.seek(512); f.write(bytes(header))
f.close()
PY
}

echo "== 1. complete install: the root partition carries the real OFS type =="
new_disk "$D/full.img"
install_on full "$D/full.img" ""
grep -qa "install: done" "$D/full.txt" && ok "installer reports done" || bad "installer did not finish: $(grep -a 'install: ' "$D/full.txt" | tail -2 | tr '\n' ' ')"
[ "$(ofs_type_byte "$D/full.img")" = 1 ] && ok "root partition type is sealed (byte 6 = 1)" || bad "root partition type not sealed"
boot_from_disk bootfull "$D/full.img"
grep -qa "osum: rootpart=" "$D/bootfull.txt" && ok "kernel boots the installed disk" || bad "kernel did not find the root on the complete install"

echo "== 2. interrupted install (ESP too small for the kernel): root is NOT picked =="
new_disk "$D/half.img"
install_on half "$D/half.img" "--esp $TINY_ESP_SECTORS"
grep -qa "install: ERROR" "$D/half.txt" && ok "installer failed as arranged" || bad "installer did not fail: no half install to test"
grep -qa "install: done" "$D/half.txt" && bad "failed install still printed done" || ok "no done line on the failed install"
[ "$(ofs_type_byte "$D/half.img")" = 2 ] && ok "root partition type stays pending (byte 6 = 2)" || bad "pending type missing on the failed install"
boot_from_disk boothalf "$D/half.img"
grep -qa "osum: rootpart=" "$D/boothalf.txt" && bad "kernel took the root of a half install" || ok "kernel did not take the half root"
grep -qa "rootsel: ide incomplete install, skipped" "$D/boothalf.txt" && ok "log line: incomplete install, skipped" || bad "skip line missing"

echo "== 3. counter-proof: the same disk with the type sealed by hand is taken =="
seal_by_hand "$D/half.img"
boot_from_disk bootsealed "$D/half.img"
grep -qa "osum: rootpart=" "$D/bootsealed.txt" && ok "sealed type: root is mounted (the type byte decides)" || bad "sealed half disk not mounted"

echo "HALFINSTALL: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
