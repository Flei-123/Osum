#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/flap.sh -- connections, DNS and ping work again after a rejoin and after the access point went deaf.
#
# Usage: bash tools/wlan/flap.sh       (heavy: 1 kernel build, 2 QEMU boots)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
SNAPS=${WLANFLAP_SNAPS:-7}
SNAP_SEC=${WLANFLAP_SNAP_SEC:-6}
FLAP_SNAPS=${WLANFLAP_FLAP_SNAPS:-3}

card_setup WLANFLAP sh echo cat sleep ping host dhcp burn wget wlanctl

{
    echo 'echo ==START=='
    card_wait "$SNAPS" "$SNAP_SEC"
    echo 'echo ==UP=='
    echo 'cat /proc/wlan'
    echo 'dhcp'
    echo 'wget -q http://192.168.77.1/big'
    echo 'echo ==WGET0=='
    echo 'host store.fleitec.com'
    echo 'echo ==HOST0=='
    echo 'wget -q http://192.168.77.1/hold &'
    echo 'sleep 4'
    echo 'netstat'
    echo 'echo ==HELD=='
    echo 'wlanctl connect OrientFake orient-fake-pw1'
    card_wait "$FLAP_SNAPS" "$SNAP_SEC"
    echo 'echo ==AFTERFLAP=='
    echo 'cat /proc/wlan'
    echo 'netstat'
    echo 'echo ==NETSTAT2=='
    echo 'ping -c 2 192.168.77.1'
    echo 'echo ==PING1=='
    echo 'wget -q http://192.168.77.1/big'
    echo 'echo ==WGET1=='
    echo 'dhcp'
    echo 'host store.fleitec.com'
    echo 'echo ==HOST1=='
    echo 'wget -q http://192.168.77.1/big'
    echo 'echo ==WGET2=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/s.sh"

printf 'nameserver 192.168.1.1\nfallback 1.1.1.1\n' > "$T/resolv.old"
for n in c e; do card_image $n "$T/s.sh" "/etc/wlan.conf=$T/good.conf" "/etc/resolv.conf=$T/resolv.old"; done

check_flap() {
    local f=$1 tag=$2
    has "$f" '==END==' "$tag: system keeps running"
    section "$f" UP WGET0 | grep -aq 'octets\|status 200' || true
    section "$f" UP WGET0 > "$T/$tag.w0"
    has "$T/$tag.w0" 'status 200' "$tag: wget before the flap"
    section "$f" WGET0 HOST0 | grep -aq '93.184.216.34' && ok "$tag: host before the flap" || bad "$tag: host before the flap"
    section "$f" AFTERFLAP PING1 > "$T/$tag.p"
    has "$T/$tag.p" 'octets from 192.168.77.1' "$tag: ping after the flap"
    section "$f" PING1 WGET1 > "$T/$tag.w1"
    has "$T/$tag.w1" 'status 200' "$tag: new TCP connection after the flap"
    has "$T/$tag.w1" 'octets 131072' "$tag: whole body after the flap"
    section "$f" WGET1 HOST1 | grep -aq '93.184.216.34' && ok "$tag: host after the flap" || bad "$tag: host after the flap"
    section "$f" HOST1 WGET2 > "$T/$tag.w2"
    has "$T/$tag.w2" 'status 200' "$tag: wget after host after the flap"
}

echo "-- A: rejoin while idle: new connections and DNS afterwards"
card_run c "iwlfhtest iwlfhbind nic"
check_flap "$T/c.klar" rejoin

echo "-- B: AP goes deaf after the lease: probe, loss, reconnect, then the same traffic"
card_run e "iwlfhtest iwlfhbind iwlfhdrop nic"
check_flap "$T/e.klar" drop
has "$T/e.klar" 'wlan: link lost 1' "drop: the loss is detected"

card_done
