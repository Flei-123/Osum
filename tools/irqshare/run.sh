#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
LEASE=10.0.2.15
LEASE_LIMIT_S=${IRQSHARE_LIMIT_S:-60}
NIC_SLOT=0x4
XHCI_SLOT=0x8
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=${IRQSHARE_OUT:-$(mktemp -d)}; mkdir -p "$D"
QPID=""
cleanup() { [ -n "$QPID" ] && kill "$QPID" 2>/dev/null; [ -z "${IRQSHARE_OUT:-}" ] && rm -rf "$D"; }
trap cleanup EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
. tools/lib/oldtree.sh

mkdir -p "$D/bin" "$D/old"
bash tools/sync/build.sh "$D/bin" 0 sh sleep echo dhcp ping cat > "$D/b.txt" 2>&1 || { tail "$D/b.txt"; exit 1; }
./tools/build-kernel.sh "$D/new.img" --stufe 0 > "$D/kn.txt" 2>&1 || { tail "$D/kn.txt"; exit 1; }
old_tree "${IRQSHARE_BASE:-origin/main}" "$D/old"
(cd "$D/old" && ./tools/build-kernel.sh "$D/old.img" --stufe 0 > "$D/ko.txt" 2>&1) || { tail "$D/ko.txt"; exit 1; }
printf 'echo ==START==\ndhcp daemon t1=12 &\nsleep 900\n' > "$D/s.sh"
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 8000 /bin/ /t/ /etc/ /proc/ \
    /bin/sh="$D/bin/sh.elf" /bin/sleep="$D/bin/sleep.elf" /bin/echo="$D/bin/echo.elf" \
    /bin/dhcp="$D/bin/dhcp.elf" /bin/ping="$D/bin/ping.elf" /bin/cat="$D/bin/cat.elf" \
    "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || { tail "$D/mkfs.txt"; exit 1; }

clean_text() { tr -cd '\11\12\15\40-\176' < "$D/$1.txt"; }

run_case() {
    local n=$1 kernel=$2
    cp "$D/d.img" "$D/disk-$n.img"
    : > "$D/$n.txt"
    timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 2 -kernel "$kernel" -m 512 \
        -append "osum nokbd nosched noproc nofs noring3 usb hidgen nic nip=169.254.10.1/16 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
        -serial "file:$D/$n.txt" -display none -no-reboot \
        -drive "file=$D/disk-$n.img,format=raw,if=ide,index=0" \
        -netdev user,id=pn0 -device e1000,netdev=pn0,id=nic0,addr=$NIC_SLOT \
        -device nec-usb-xhci,id=xh0,addr=$XHCI_SLOT,msi=off,msix=off -device usb-tablet,bus=xh0.0 >/dev/null 2>&1 &
    QPID=$!
    local t0
    t0=$(date +%s)
    while [ $(( $(date +%s) - t0 )) -lt "$LEASE_LIMIT_S" ]; do
        [ "$(clean_text "$n" | grep -ac "dhcp: ack ip=$LEASE")" -ge 1 ] && break
        clean_text "$n" | grep -aq 'hang: detected' && break
        sleep 0.5
    done
    sleep 2
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
}

line_of() { clean_text "$1" | grep -a "pci: 00:0[48].0" | sed -n 's/.* irq=\([0-9]*\).*/\1/p' | tr '\n' ' '; }

for c in new old; do
    kernel="$D/$c.img"
    run_case "$c" "$kernel"
    echo "        $c: irq lines (nic xhci) = $(line_of "$c")"
done
same=$(line_of new | awk '{print ($1 != "" && $1 == $2) ? "yes" : "no"}')
[ "$same" = yes ] && ok "test bed: NIC and xHCI share one interrupt line" || bad "test bed: NIC and xHCI do not share a line"
[ "$(clean_text new | grep -ac "dhcp: ack ip=$LEASE")" -ge 1 ] && ok "shared line: lease obtained" || bad "shared line: no lease"
clean_text new | grep -aq 'hang: detected' && bad "shared line: hang reported" || ok "shared line: no hang"
[ "$(clean_text new | grep -ac 'usb: devices=1')" -ge 1 ] && ok "shared line: xHCI tablet enumerated" || bad "shared line: tablet not enumerated"
clean_text new | grep -aq 'apic: shared line gsi=11' && ok "shared line: both vectors chained on gsi 11" || bad "shared line: no chaining logged"
clean_text old | grep -aq 'apic: shared line' && bad "counter-proof: old kernel already chains" || ok "counter-proof: old kernel does not chain (second device overwrites the first route)"
echo "IRQSHARE: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
