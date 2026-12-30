#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/net.sh -- wlan0 as a network card: ARP and ICMP through the stack, the uplink choice next to a wired card, a
# burst of 24 answers without a dropped frame.
# CONTROLS: noupprefer keeps the wired uplink; without /etc/wlan.conf nothing leaves the card.
#
# Usage: bash tools/wlan/net.sh        (heavy: 1 kernel build, 5 QEMU boots)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
SNAPS=${WLANNET_SNAPS:-8}
SNAP_SEC=${WLANNET_SNAP_SEC:-6}

card_setup WLANNET sh echo cat sleep ping burn
make_script() { # target
    {
        echo 'echo ==START=='
        card_wait "$SNAPS" "$SNAP_SEC"
        echo 'echo ==WAITED=='
        echo 'cat /proc/wlan'
        echo "ping -c 3 $1"
        echo 'echo ==PING1=='
        echo 'cat /proc/wlan'
        echo 'echo ==END=='
    } > "$T/s.sh"
}
make_script 192.168.77.1
{
    echo 'echo ==START=='
    card_wait "$SNAPS" "$SNAP_SEC"
    echo 'echo ==WAITED=='
    echo 'ping -c 1 192.168.77.1'
    echo 'cat /proc/wlan'
    echo 'echo ==BEFORE=='
    echo 'burn 1500 &'
    echo 'burn 1500 &'
    echo 'ping -c 1 -s 150 192.168.77.1'
    echo 'echo ==BURST=='
    echo 'sleep 4'
    echo 'cat /proc/wlan'
    echo 'echo ==AFTER=='
    echo 'ping -c 1 -s 150 192.168.77.1'
    echo 'sleep 4'
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/sg.sh"

card_image g "$T/sg.sh" "/etc/wlan.conf=$T/good.conf"
for n in c e f; do card_image $n "$T/s.sh" "/etc/wlan.conf=$T/good.conf"; done
card_image d "$T/s.sh"

echo "-- C: wlan0 up on the fake AP: ARP + ICMP echo through the stack"
card_run c "iwlfhtest iwlfhbind nic"
C="$T/c.klar"
has "$C" 'fakeap: m4 ok' "link up (handshake done)"
has "$C" 'auto=up rc=0' "autostart up"
has "$C" 'fakeap: arp' "ARP request for the gateway reached the AP"
has "$C" 'fakeap: echo' "AP mirrors the ARP broadcast (group key) in the same burst as the reply"
has "$C" 'fakeap: icmp' "ICMP echo reached the AP"
section "$C" WAITED PING1 > "$T/p1.txt"
grep -aqE 'octets from 192\.168\.77\.1' "$T/p1.txt" && ok "ping gateway answered" || { bad "ping gateway not answered"; head -12 "$T/p1.txt"; }
has "$C" 'stack wired=1 uplink=0' "/proc/wlan stack line: wired, uplink card 0"
grep -aqE 'stack wired=1 .* dns=[0-9.]+ nstate=3 noview=[0-9]+' "$C" && ok "/proc/wlan stack line: link state + noview counter" || bad "/proc/wlan stack line: nstate/noview fields missing"
awk '/==PING1==/{f=1} f' "$C" | grep -aqE 'stack wired=1 .* gwmac=[0-9a-f]{2}:' && ok "/proc/wlan stack line: gateway MAC learned" || bad "/proc/wlan stack line: no gateway MAC"
grep -aqE 'stack wired=1 .* drop=[0-9]+ echo=[0-9]+ .*dns=' "$C" && ok "/proc/wlan stack line: drop/echo/dns fields" || bad "/proc/wlan stack line: drop/echo/dns fields missing"
awk '/==PING1==/{f=1} f' "$C" | grep -aqE 'wire arp tx=[0-9]+ rxrq=[0-9]+ rxrp=[0-9]+ .* icmp tx=3 rxrep=3 rxoth=[0-9]+ stk icmp=3 echo=3 .* err conv=0 send=0 last=0' && ok "/proc/wlan wire line: ARP answered, 3 echo requests, 3 echo replies, no send errors" || { bad "/proc/wlan wire line wrong"; awk '/==PING1==/{f=1} f' "$C" | grep -a 'wire arp' | head -2; }
has "$C" '==END==' "system keeps running"

echo "-- E: e1000 + wlan0: the WLAN link becomes the uplink, ping goes over WLAN"
card_run e "iwlfhtest iwlfhbind nic wlanfirst wlanforce" $CARD_E1000
E="$T/e.klar"
has "$E" 'auto=up rc=0' "two cards: autostart up"
has "$E" 'stack wired=1 uplink=1' "two cards: uplink is the WLAN card"
section "$E" WAITED PING1 > "$T/p2.txt"
grep -aqE 'octets from 192\.168\.77\.1' "$T/p2.txt" && ok "two cards: ping over WLAN answered" || { bad "two cards: ping over WLAN not answered"; head -12 "$T/p2.txt"; }
has "$E" '==END==' "two cards: system keeps running"

echo "-- F: control noupprefer: uplink stays on the e1000, ping over WLAN fails"
card_run f "iwlfhtest iwlfhbind nic noupprefer" $CARD_E1000
F="$T/f.klar"
has "$F" 'auto=up rc=0' "control: autostart up"
has "$F" 'stack wired=1 uplink=0' "control: uplink stays on the e1000"
section "$F" WAITED PING1 > "$T/p3.txt"
grep -aqE 'octets from 192\.168\.77\.1' "$T/p3.txt" && bad "control: ping answered without uplink_prefer" || ok "control: no ping reply without uplink_prefer"

echo "-- G: burst of 24 echo replies in one go: the stack receive ring must not drop frames"
card_run g "iwlfhtest iwlfhbind nic"
G="$T/g.klar"
has "$G" 'auto=up rc=0' "burst: autostart up" 
section "$G" WAITED BEFORE > "$T/g0.txt"
section "$G" BEFORE BURST > "$T/g1.txt"
section "$G" BURST AFTER > "$T/g2.txt"
section "$G" AFTER END > "$T/g3.txt"
first_field() { grep -aoE "$2=[0-9]+" "$1" | head -1 | cut -d= -f2; }
R0=$(first_field "$T/g0.txt" rx); D0=$(first_field "$T/g0.txt" drop)
R1=$(first_field "$T/g2.txt" rx); D1=$(first_field "$T/g2.txt" drop)
R2=$(first_field "$T/g3.txt" rx); D2=$(first_field "$T/g3.txt" drop)
echo "  rx/drop: warmup ${R0:-?}/${D0:-?} after burst 1 ${R1:-?}/${D1:-?} after burst 2 ${R2:-?}/${D2:-?}"
[ -n "$R0" ] && [ -n "$R1" ] && [ $((R1 - R0)) -ge 24 ] && ok "burst 1: all 24 replies reached the stack" || bad "burst 1: fewer than 24 replies reached the stack"
[ -n "$D1" ] && [ "$D1" -eq "${D0:-0}" ] && ok "burst 1: no frame dropped by the receive ring" || bad "burst 1: receive ring dropped frames"
[ -n "$R2" ] && [ -n "$R1" ] && [ $((R2 - R1)) -ge 24 ] && ok "burst 2: all 24 replies reached the stack" || bad "burst 2: fewer than 24 replies reached the stack"
[ -n "$D2" ] && [ "$D2" -eq "${D0:-0}" ] && ok "burst 2: no frame dropped by the receive ring" || bad "burst 2: receive ring dropped frames"
has "$G" 'fakeap: icmp' "burst: AP saw the echo request"
has "$G" '==END==' "burst: system keeps running"

echo "-- D: no conf: no stack on wlan0, ping cannot succeed"
card_run d "iwlfhtest iwlfhbind nic"
D="$T/d.klar"
hasnot "$D" 'fakeap: arp' "no ARP without a link"
hasnot "$D" 'octets from' "no ping reply"
has "$D" '==END==' "system keeps running"

card_done
