#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
command -v qemu-system-x86_64 >/dev/null || { echo "LKPI-RTW89-QEMU: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
fin() { echo "LKPI-RTW89-QEMU: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
FW_FILE="${RTW_FW_FILE:-$(bash compat/linuxkpi/fetch.sh fw-rtw8852b "$D/fw" 2>/dev/null)}"
[ -f "$FW_FILE" ] || { echo "LKPI-RTW89-QEMU: skipped, firmware not fetchable from sources.tsv"; exit 0; }
FW_NAME=$(basename "$FW_FILE")

RTW_FW_FILE="$FW_FILE" bash compat/linuxkpi/rtwmod.sh "$D/m" > "$D/mod.txt" 2>&1 && ok "rtw89 and shim build, closure ok, modules signed" || { bad "module build"; tail -5 "$D/mod.txt"; fin; }
FW_LINE=$(cat "$D/m/rtw89.fw")
PK=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/rtw89.omod" "$D/pk" lkpi-rtw89 "pci 1234:11e8" "$FW_LINE" 2> "$D/pack.txt")
[ -f "$PK/driver.inf" ] && ok "store package built (edu match: the QEMU stand-in for the 10ec:b852 slot)" || { bad "package"; cat "$D/pack.txt"; fin; }
PROGS="sh cat echo drvctl sleep"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
if [ -n "${LKPI_RTW_KERNEL:-}" ]; then cp "$LKPI_RTW_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6; do echo 'sleep 5'; done
    echo 'echo ==WAITED=='
    echo 'cat /proc/drivers'
    echo 'drvctl list'
    echo 'echo ==END=='
} > "$D/s.sh"
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'tiers=native\n' > "$D/conf-native"
mkimg() {
    local name=$1 conf=$2 f files="/lib/drivers/ /lib/firmware/ /lib/firmware/$FW_NAME=$FW_FILE /lib/drivers/$(basename "$PK")/"
    for f in $(ls "$PK"); do files="$files /lib/drivers/$(basename "$PK")/$f=$PK/$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 40000 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$D/s.sh" "/etc/drvstore.conf=$conf" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1
    timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 768 \
        -append "osum vfs nic script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -nic none -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
mkimg load "$D/conf-both"
mkimg native "$D/conf-native"
runvm load &
runvm native &
wait
for v in load native; do
    has "$D/$v.klar" "==END==" "$v: script ran to the end"
    hasnot "$D/$v.klar" "EXCEPTION" "$v: no kernel exception"
    hasnot "$D/$v.klar" "module: too big" "$v: loader accepts the module"
done
has "$D/load.klar" "drvstore: fw ok $FW_NAME" "load: kernel served the pinned firmware to the module"
hasnot "$D/load.klar" "drvstore: fw error" "load: no firmware error"
has "$D/load.klar" "no matching device 1234:11e8" "load: rtw89 init ran inside the kernel and its id table (10ec:b852) rejects the stand-in device"
hasnot "$D/load.klar" "double free" "load: shim heap reports no double free"
hasnot "$D/native.klar" "drvstore: fw ok" "control: tier native never loads the compat module or its firmware"
hasnot "$D/native.klar" "no matching device" "control: tier native never runs the rtw89 init"
fin
