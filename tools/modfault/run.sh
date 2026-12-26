#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasre() { grep -qaE -- "$2" "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
command -v qemu-system-x86_64 >/dev/null || { echo "MODFAULT: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
fin() { echo "MODFAULT: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

build_module() {
    bash tools/module/build.sh "$D/$1.omod" --source "module/store/$1.fi" > "$D/m-$1.txt" 2>&1 && ok "$1 module builds and is signed" || { bad "$1 module"; tail -5 "$D/m-$1.txt"; fin; }
    mkdir -p "$D/pk-$1"
    python3 tools/drvstore/mkpkg.py build "$D/pk-$1" --module "$D/$1.omod" --name "$1" --match "pci 1234:11e8" > /dev/null
}
make_image() {
    local name=$1 files="/lib/drivers/ /lib/drivers/$1/" f
    cat > "$D/s-$name.sh" <<EOS
echo ==RUN==
drvctl load $name
drvctl load $name
cat /proc/drivers
cat /proc/modules
dmesg
echo ==END==
EOS
    for f in $(ls "$D/pk-$name/$name"); do files="$files /lib/drivers/$name/$f=$D/pk-$name/$name/$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 20000 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$D/s-$name.sh" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
run_vm() {
    local name=$1
    timeout 200 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 512 \
        -append "osum vfs script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -vga none -device bochs-display -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
PROGS="sh cat echo drvctl dmesg"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
build_module faultdemo
build_module spindemo
build_module stackdemo
if [ -n "${MODFAULT_KERNEL:-}" ]; then cp "$MODFAULT_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
make_image faultdemo
make_image spindemo
make_image stackdemo
run_vm faultdemo &
run_vm spindemo &
run_vm stackdemo &
wait
for case in faultdemo spindemo stackdemo; do
    has "$D/$case.klar" "$case: run" "$case: the module entry ran"
    hasnot "$D/$case.klar" "EXCEPTION" "$case: the kernel did not stop"
    has "$D/$case.klar" "==END==" "$case: the script ran to the end"
    [ "$(grep -ca "^$case: run" "$D/$case.klar")" -eq 1 ] && ok "$case: the faulted module is never entered again" || bad "$case: module entered more than once"
    has "$D/$case.klar" "load $case none" "$case: the second load is refused: package retired"
    hasnot "$D/$case.klar" "load $case busy" "$case: the driver store gate is free after the cut-off"
    hasnot "$D/$case.klar" " binding=" "$case: no bind is shown as running after the cut-off"
    hasre "$D/$case.klar" ": fault base,cr2: 0x[0-9a-f]+ 0x" "$case: klog records module base and cr2 under the module name"
    hasre "$D/$case.klar" "^[a-z]+ [0-9]+ Faulted refs=[0-9]+ base=0x[0-9a-f]{16}" "$case: /proc/modules lists the retired module with size and base"
    hasre "$D/$case.klar" "drvstore: bind begin" "$case: klog records the bind start"
    hasre "$D/$case.klar" "drvstore: bind provider ok|drvstore: bind end" "$case: klog records bind progress"
done
hasre "$D/faultdemo.klar" ": fault vec,offset: 0xe 0x[0-9a-f]+" "klog carries vector and module offset of the fault"
hasre "$D/spindemo.klar" ": fault vec,offset: 0x100 0x[0-9a-f]+" "klog carries the deadline vector and the loop offset"
hasre "$D/faultdemo.klar" 'module: fault .* vec 14 at 0x[0-9a-f]+ cr2 0x0*431bde820c7' "the fault is reported with module name, offset and address"
hasre "$D/spindemo.klar" 'module: fault .* vec 256 at 0x[0-9a-f]+' "the endless loop is cut off by the call deadline and reported"
hasre "$D/stackdemo.klar" 'module: fault .* vec 6 at 0x[0-9a-f]+' "a fault on a stack inside the module image is unwound like any other"
fin
