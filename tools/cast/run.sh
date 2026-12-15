#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/cast/run.sh -- wireless screen transfer gate (two QEMU machines on user networking):
#   sender VM   castd serves a deterministic test pattern as MJPEG over HTTP (plus a frozen counter-proof instance and a scaled one)
#   receiver VM castrecv connects to a host MJPEG server, decodes, prints sample pixels; the stream pauses 4.5 s to prove freeze detection
# The host side (tools/cast/gate.py) compares received pixels against the pattern, measures frame times and the stall detector.
#
#   bash tools/cast/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'kill $QP1 $QP2 2>/dev/null; rm -rf "$T"' EXIT
QP1=""; QP2=""
command -v qemu-system-x86_64 >/dev/null || { echo "CAST: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh
P1=$((47600 + ($$ % 100) * 4)); P2=$((P1 + 1)); P3=$((P1 + 2)); PR=$((P1 + 3))
PROGS="init sh sleep echo dhcp cat castrecv castd"

bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; echo "CAST: build failed"; exit 1; }
KERNEL=${CAST_KERNEL:-}
if [ -z "$KERNEL" ]; then
    KERNEL=$T/k.mb
    bash tools/build-kernel.sh "$KERNEL" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; echo "CAST: kernel build failed"; exit 1; }
fi

# Sender options live in scripts; CAST_PCAP=<prefix> adds a filter-dump pcap per VM (<prefix>.send.pcap / .recv.pcap) for network debugging.
printf '/bin/castd -p 8554 -t 320x200 -a 10.0.2.2 -n gate\n' > "$T/cast1.sh"
printf '/bin/castd -p 8555 -t 320x200 -F 5 -n frozen\n' > "$T/cast2.sh"
printf '/bin/castd -p 8556 -t 1280x720 -f 5 -n big\n' > "$T/cast3.sh"
printf '/bin/castrecv 10.0.2.2 %s -i 150000\n' "$PR" > "$T/recv.sh"
cat > "$T/inittab.send" <<'TAB'
dhcp:*:once:/bin/dhcp
cast1:*:respawn:/bin/sh /etc/cast1.sh:netz
cast2:*:respawn:/bin/sh /etc/cast2.sh:netz
cast3:*:respawn:/bin/sh /etc/cast3.sh:netz
TAB
cat > "$T/inittab.recv" <<'TAB'
dhcp:*:once:/bin/dhcp
recv:*:once:/bin/sh /etc/recv.sh:netz
TAB
printf 'konsole\n' > "$T/ziel"
SPEC=""
for p in $PROGS; do SPEC="$SPEC /bin/$p=$T/bin/$p.elf@755:0:0"; done
for role in send recv; do
    bash tools/mkfsfi/mkfs.sh build "$T/$role.img" 20480 --v3 /bin/ /etc/ /run/ /var/ /var/log/@755:0:0 /proc/ /tmp/ \
        $SPEC /etc/inittab="$T/inittab.$role"@644:0:0 /etc/ziel="$T/ziel"@644:0:0 /etc/cast1.sh="$T/cast1.sh"@755:0:0 /etc/cast2.sh="$T/cast2.sh"@755:0:0 /etc/cast3.sh="$T/cast3.sh"@755:0:0 /etc/recv.sh="$T/recv.sh"@755:0:0 > "$T/mkfs.$role.txt" 2>&1 \
        || { tail "$T/mkfs.$role.txt"; echo "CAST: mkfs $role failed"; exit 1; }
done

ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
boot() { # role hostfwd-extra
    timeout 600 qemu-system-x86_64 -accel $ACC -kernel "$KERNEL" -m 512 \
        -append "osum console=ttyS0 vfs usb usbpoll nic nip=169.254.10.1/16 nwait=0" \
        -serial "file:$T/ser.$1.txt" -display none -no-reboot \
        -drive "file=$T/$1.img,format=raw,if=ide" \
        -netdev "user,id=n0$2" \
        ${CAST_PCAP:+-object "filter-dump,id=fd$1,netdev=n0,file=$CAST_PCAP.$1.pcap"} \
        -device qemu-xhci,id=x0 -device usb-net,netdev=n0,mac=52:54:00:12:34:7$3 \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/qemu.$1.out" 2>&1 &
}
boot send ",hostfwd=tcp:127.0.0.1:$P1-:8554,hostfwd=tcp:127.0.0.1:$P2-:8555,hostfwd=tcp:127.0.0.1:$P3-:8556" 7; QP1=$!
boot recv "" 8; QP2=$!

python3 -I tools/cast/gate.py all "$P1" "$P2" "$P3" "$PR" "$T/ser.recv.txt" 2>&1 | tee "$T/gate.txt"
rc=${PIPESTATUS[0]}
echo "---- castd stage times (sender serial)"
tr -cd '\11\12\15\40-\176' < "$T/ser.send.txt" | grep -a 'castd: frame' | head -6
[ "$rc" = 0 ] || { echo "---- sender serial tail"; tr -cd '\11\12\15\40-\176' < "$T/ser.send.txt" | tail -25; echo "---- receiver serial tail"; tr -cd '\11\12\15\40-\176' < "$T/ser.recv.txt" | tail -25; }
exit "$rc"
