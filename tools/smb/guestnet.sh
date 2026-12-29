#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by gates that need an OrientOS guest talking to Samba: a netns, a veth pair and the frame bridge.
# The caller sets NS V0 V1 QPORT BPORT TMPD NIC K (kernel), builds $TMPD/bridge and $TMPD/disk.raw.

wire_up() {
    ip netns del "$NS" 2>/dev/null; ip link del "$V0" 2>/dev/null
    ip netns add "$NS"
    ip link add "$V0" type veth peer name "$V1"
    ip link set "$V1" netns "$NS"
    ip netns exec "$NS" ip addr add 10.9.0.1/24 dev "$V1"
    ip netns exec "$NS" ip link set "$V1" up
    ip netns exec "$NS" ip link set lo up
    ip link set "$V0" up
    ethtool -K "$V0" tx off rx off tso off gso off gro off >/dev/null 2>&1
    ip netns exec "$NS" ethtool -K "$V1" tx off rx off tso off gso off gro off >/dev/null 2>&1
    "$TMPD/bridge" "$V0" "$BPORT" "$QPORT" 2>"$TMPD/br.log" & BRPID=$!
    sleep 0.4
}
wire_down() {
    samba_stop
    [ -n "$BRPID" ] && kill "$BRPID" 2>/dev/null; BRPID=""
    ip netns del "$NS" 2>/dev/null; ip link del "$V0" 2>/dev/null
}
run_osum() { # <script> <out>; GUEST_RTC=<iso date> sets the clock of the guest
    cp "$TMPD/disk.raw" "$TMPD/run.raw"
    timeout "${RUN_LIMIT:-240}" qemu-system-x86_64 -kernel "$K" -m "${GUEST_MEM:-256}" \
        -append "osum nokbd nosched noproc nofs noring3 nic nip=10.9.0.2/24 ngw=10.9.0.1 nsvc=0 nwait=0 script=$1;exit" \
        -serial "file:$2" -display none -no-reboot \
        -drive "file=$TMPD/run.raw,format=raw,if=ide,index=0" \
        -netdev "socket,id=n0,udp=127.0.0.1:$BPORT,localaddr=127.0.0.1:$QPORT" \
        -device "$NIC,netdev=n0,mac=52:54:00:aa:bb:cc" \
        ${GUEST_RTC:+-rtc "base=$GUEST_RTC,clock=vm"} \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}
