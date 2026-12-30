#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/dns.sh -- names resolve over Wi-Fi: over WLAN alone and after the uplink moved from a wired card, under CPU
# load and after a download; unanswered queries end.
#
# Usage: bash tools/wlan/dns.sh        (heavy: 1 kernel build, 2 QEMU boots)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
SNAPS=${WLANDNS_SNAPS:-8}
SNAP_SEC=${WLANDNS_SNAP_SEC:-6}

card_setup WLANDNS sh echo cat sleep ping host dhcp burn wget

{
    echo 'echo ==START=='
    card_wait "$SNAPS" "$SNAP_SEC"
    echo 'echo ==WAITED=='
    echo 'cat /proc/wlan'
    echo 'dhcp'
    echo 'cat /etc/resolv.conf'
    echo 'host -v store.fleitec.com'
    echo 'echo ==HOST1=='
    echo 'host store.fleitec.com'
    echo 'echo ==HOST2=='
    echo 'host -t aaaa store.fleitec.com'
    echo 'echo ==HOST3=='
    echo 'host -v -s 192.168.77.99 silent.example'
    echo 'echo ==SILENT1=='
    echo 'host -v -s 1.1.1.1 silent.example'
    echo 'echo ==SILENT2=='
    echo 'burn 2500 &'
    echo 'host store.fleitec.com'
    echo 'echo ==LOADED=='
    echo 'wget -q http://192.168.77.1/big'
    echo 'echo ==WGET1=='
    echo 'host store.fleitec.com'
    echo 'echo ==AFTERWGET=='
    echo 'ping -c 2 192.168.77.1'
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/s.sh"

printf 'nameserver 192.168.1.1\nfallback 1.1.1.1\n' > "$T/resolv.old"
for n in c e; do card_image $n "$T/s.sh" "/etc/wlan.conf=$T/good.conf" "/etc/resolv.conf=$T/resolv.old"; done

check_host() {
    local f=$1 tag=$2
    section "$f" WAITED HOST1 > "$T/$tag.h1"
    section "$f" HOST1 HOST2 > "$T/$tag.h2"
    section "$f" HOST2 HOST3 > "$T/$tag.h3"
    has "$T/$tag.h1" 'nameserver 192.168.77.1' "$tag: resolv.conf names the AP"
    has "$T/$tag.h1" '93.184.216.34' "$tag: host -v resolves the A record"
    has "$T/$tag.h2" '93.184.216.34' "$tag: host resolves again"
    hasnot "$T/$tag.h3" '93.184.216.34' "$tag: AAAA query gets no A answer"
    has "$f" '==SILENT1==' "$tag: unanswered on-link query ends"
    has "$f" '==SILENT2==' "$tag: unanswered off-link query ends"
    section "$f" SILENT1 SILENT2 > "$T/$tag.s2"
    section "$f" HOST3 SILENT1 > "$T/$tag.s1"
    hasnot "$T/$tag.s1" '93.184.216.34' "$tag: control: unanswered on-link query yields no address"
    hasnot "$T/$tag.s2" '93.184.216.34' "$tag: control: unanswered off-link query yields no address"
    section "$f" SILENT2 LOADED | grep -aq '93.184.216.34' && ok "$tag: host resolves under CPU load" || bad "$tag: host under load failed"
    section "$f" LOADED WGET1 > "$T/$tag.w"
    has "$T/$tag.w" 'octets 131072' "$tag: wget over WLAN gets the whole 128 KiB body"
    has "$T/$tag.w" 'status 200' "$tag: wget over WLAN status 200"
    section "$f" WGET1 AFTERWGET | grep -aq '93.184.216.34' && ok "$tag: host resolves after the download" || bad "$tag: host after download failed"
    has "$f" 'fakeap: tcp' "$tag: TCP SYN reached the AP"
    has "$f" 'fakeap: dns' "$tag: DNS query reached the AP"
    has "$f" 'octets from 192.168.77.1' "$tag: ping after DNS works"
    has "$f" '==END==' "$tag: system keeps running"
}

echo "-- A: WLAN only: host resolves through the AP"
card_run c "iwlfhtest iwlfhbind nic"
check_host "$T/c.klar" wlan
has "$T/c.klar" 'dns=192.168.77.1' "wlan: stack line names the WLAN DNS"

echo "-- B: e1000 + WLAN with wlanfirst: uplink switch to WLAN, host resolves through the AP"
card_run e "iwlfhtest iwlfhbind nic wlanfirst wlanforce" $CARD_E1000
check_host "$T/e.klar" both
has "$T/e.klar" 'stack wired=1 uplink=1' "both: uplink is the WLAN card"

card_done
