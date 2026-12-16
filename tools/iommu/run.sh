#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/iommu/run.sh -- QEMU gate: Intel VT-d driver (boot word iommu) with the edu DMA device.
# A: edu isolated -> granted DMA works, ungranted device read/write faults and is blocked.
# B: counter-proof, edu left in pass-through -> same accesses succeed, no fault, write lands.
# C: no boot word -> translation stays off, DMA counters still visible in /proc/dmar.
# D: firmware left translation on (word dmarsim): dmarctl turns it off, then the driver takes over.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasre() { grep -qaE -- "$2" "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
PROGS="sh cat echo"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/b.txt"; echo "IOMMU: $pass passed, $fail failed"; exit 1; }
./tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; echo "IOMMU: $pass passed, $fail failed"; exit 1; }
cat > "$D/s.sh" <<'EOS'
echo ==DMAR==
cat /proc/dmar
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"
# edu's own DMA address mask defaults to 28 bits; the kernel hands out frames above that.
runvm() {
    local name=$1 words=$2; shift 2
    cp "$D/d.img" "$D/d-$name.img"
    timeout 170 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k0.img" -m 512 \
        -machine q35 -device intel-iommu -device edu,dma_mask=0xffffffff \
        -append "osum vfs $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 "$@" >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
runvm iso "iommu iommutest"
runvm open "iommu iommutestopen"
runvm off ""
runvm sim "dmarsim iommu iommutest"
# A: isolation works
has "$D/iso.klar" "iommu: on unit=0" "iso: translation switched on"
hasre "$D/iso.klar" "iommu: on unit=0 base=0xfed90000 levels=3 pass=[0-9]+ isolated=1" "iso: one domain, rest pass-through"
hasre "$D/iso.klar" "iommu: selftest edu [0-9a-f]{2}:[0-9a-f]{2}\.[0-9]" "iso: edu found"
has "$D/iso.klar" "iommu: selftest roundtrip ok" "iso: granted DMA round trip"
hasre "$D/iso.klar" "iommu: selftest ungranted rd faults=[1-9]" "iso: ungranted device read faults"
hasre "$D/iso.klar" "iommu: selftest ungranted wr faults=[1-9]" "iso: ungranted device write faults"
has "$D/iso.klar" "iommu: selftest ungranted wr landed=0" "iso: ungranted write did not land"
hasre "$D/iso.klar" "iommu: faults=[1-9][0-9]* last bdf=[0-9a-f:.]+ addr=0x[0-9a-f]{16} reason=" "iso: /proc/dmar fault log"
has "$D/iso.klar" "translation=on" "iso: unit register shows translation on"
hasre "$D/iso.klar" "iommu: dom 0 bdf=" "iso: domain listed"
# fault BDF is the edu BDF
edu=$(grep -aoE 'selftest edu [0-9a-f]{2}:[0-9a-f]{2}\.[0-9]' "$D/iso.klar" | head -1 | awk '{print $3}')
flt=$(grep -aoE 'ungranted rd faults=[1-9][0-9]* bdf=[0-9a-f:.]+' "$D/iso.klar" | head -1 | sed 's/.*bdf=//')
[ -n "$edu" ] && [ "$edu" = "$flt" ] && ok "iso: fault names the edu BDF ($edu)" || bad "iso: fault bdf '$flt' != edu '$edu'"
# B: counter-proof
has "$D/open.klar" "iommu: on unit=0" "open: translation on"
has "$D/open.klar" "iommu: selftest roundtrip ok" "open: round trip"
has "$D/open.klar" "iommu: selftest ungranted rd faults=0" "counter-proof: no read fault when edu is pass-through"
has "$D/open.klar" "iommu: selftest ungranted wr faults=0" "counter-proof: no write fault when edu is pass-through"
has "$D/open.klar" "iommu: selftest ungranted wr landed=1" "counter-proof: the write lands without isolation"
# C: off by default
hasnot "$D/off.klar" "iommu: on" "off: not switched on without the word"
has "$D/off.klar" "translation=off" "off: unit register shows translation off"
has "$D/off.klar" "iommu: off" "off: /proc/dmar says off"
hasre "$D/off.klar" "dma: allocs=[0-9]+ frees=[0-9]+ maps=[0-9]+" "off: dma counters in /proc/dmar"
# D: firmware-enabled translation is released first, then re-enabled by the driver
has "$D/sim.klar" "translation was on, turned off by us" "sim: dmarctl released the firmware translation"
has "$D/sim.klar" "iommu: on unit=0" "sim: driver enabled translation afterwards"
has "$D/sim.klar" "iommu: selftest roundtrip ok" "sim: granted DMA works after the hand-over"
hasre "$D/sim.klar" "iommu: selftest ungranted wr faults=[1-9]" "sim: ungranted write still faults"
for n in iso open off sim; do hasnot "$D/$n.klar" "EXCEPTION" "$n: no kernel exception"; done
echo "IOMMU: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
