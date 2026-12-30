#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/rekey.sh -- the access point renews the group key while traffic runs and the station answers.
# COUNTER-PROOF: wlnorekey, the access point drops the silent station.
#
# Usage: bash tools/wlan/rekey.sh      (heavy: 1 kernel build, 2 QEMU boots)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
SNAPS=${WLANREKEY_SNAPS:-5}
SNAP_SEC=${WLANREKEY_SNAP_SEC:-6}
PINGS=${WLANREKEY_PINGS:-24}

card_setup WLANREKEY sh echo cat sleep ping dhcp

{
    echo 'echo ==START=='
    card_wait "$SNAPS" "$SNAP_SEC"
    echo 'dhcp'
    echo "ping -c $PINGS 192.168.77.1"
    echo 'echo ==PINGS=='
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==AFTER=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/s.sh"
for n in a b; do card_image $n "$T/s.sh" "/etc/wlan.conf=$T/good.conf"; done

echo "-- A: AP rekeys the group key after traffic started; the station answers"
card_run a "iwlfhtest iwlfhbind nic fakerekey"
A="$T/a.klar"
has "$A" 'fakeap: m4 ok' "joined"
has "$A" 'fakeap: rekey m1' "AP sent group message 1"
has "$A" 'fakeap: rekey ok' "AP verified group message 2 (MIC)"
hasnot "$A" 'fakeap: rekey lost' "AP never gave up on the station"
section "$A" PINGS AFTER > "$T/a.after"
has "$T/a.after" 'octets from 192.168.77.1' "ping still works after the rekey"
section "$A" AFTER END > "$T/a.proc"
has "$T/a.proc" ' rekey=1 rekeybad=0' "/proc/wlan counts one accepted rekey"
has "$A" '==END==' "system keeps running"

echo "-- B: counter-proof wlnorekey (old behaviour): AP drops the unanswered station"
card_run b "iwlfhtest iwlfhbind nic fakerekey wlnorekey"
B="$T/b.klar"
has "$B" 'fakeap: rekey m1' "AP sent group message 1"
hasnot "$B" 'fakeap: rekey ok' "no answer without the handler"
has "$B" 'fakeap: rekey lost' "AP gave up on the station"
section "$B" AFTER END > "$T/b.after"
hasnot "$T/b.after" 'octets from 192.168.77.1' "ping dead after the lost rekey"

card_done
