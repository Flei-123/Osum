#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/bulk.sh -- a 1 MiB download survives loss, duplicates, reordering, A-MSDU, ADDBA and late TX responses.
# CONTROLS: without retransmission by the access point, and with the old TX behaviour (wlnotxwait).
#
# Usage: bash tools/wlan/bulk.sh       (heavy: 1 kernel build, 3 QEMU boots)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
SNAPS=${WLANBULK_SNAPS:-8}
SNAP_SEC=${WLANBULK_SNAP_SEC:-6}
BODY=1048576
EXPECT=$(python3 -I -c "import hashlib;print(hashlib.sha256(bytes(((j*7+3)&255) for j in range($BODY))).hexdigest())")
WORDS_ALL=${WLANBULK_WORDS:-"iwlfhtest iwlfhbind nic fakebulk fakeloss fakedup fakereord fakeamsdu faketxlag fakeaddba"}

card_setup WLANBULK sh echo cat sleep dhcp wget shasum

{
    echo 'echo ==START=='
    card_wait "$SNAPS" "$SNAP_SEC"
    echo 'echo ==WAITED=='
    echo 'dhcp'
    echo 'cat /proc/wlan'
    echo 'echo ==PRE=='
    echo 'wget -q -O /big.bin http://192.168.77.1/big'
    echo 'echo ==WGET=='
    echo 'shasum /big.bin'
    echo 'echo ==SUM=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/s.sh"
printf 'nameserver 192.168.1.1\nfallback 1.1.1.1\n' > "$T/resolv.old"

for n in a b c; do CARD_BLOCKS=40000 card_image $n "$T/s.sh" "/etc/wlan.conf=$T/good.conf" "/etc/resolv.conf=$T/resolv.old"; done

echo "-- running: full fault set, no-retransmit control, old TX behaviour control (parallel)"
only=${WLANBULK_ONLY:-abc}
case $only in *a*) CARD_TIMEOUT=1500 card_run a "$WORDS_ALL" & ;; esac
case $only in *b*) CARD_TIMEOUT=420 card_run b "iwlfhtest iwlfhbind nic fakebulk fakeloss fakenoretx" & ;; esac
case $only in *c*) CARD_TIMEOUT=1500 card_run c "$WORDS_ALL wlnotxwait" & ;; esac
wait

f=$T/a.klar
section "$f" PRE WGET > "$T/a.w"
section "$f" WGET SUM > "$T/a.s"
section "$f" SUM END > "$T/a.p"
echo "-- A: 1 MiB download with loss, duplicates, reordering, A-MSDU, ADDBA, lagging TX responses"
has "$T/a.w" "octets $BODY" "download delivers all $BODY octets"
has "$T/a.w" 'status 200' "HTTP status 200"
has "$T/a.s" "$EXPECT" "sha256 of the body matches the generator"
count_ge "$f" 'fakeap: lost' 5 "AP dropped downlink segments"
count_ge "$f" 'fakeap: dup' 5 "AP duplicated downlink segments"
count_ge "$f" 'fakeap: held' 5 "AP reordered downlink segments"
count_ge "$f" 'fakeap: retx' 3 "AP went back after duplicate ACKs"
has "$f" 'fakeap: addba req' "AP sent an ADDBA request"
has "$f" 'fakeap: addba declined' "AP received the decline (status 37)"
has "$f" '==END==' "system keeps running"
am=$(field "$T/a.p" amsdu); tf=$(field "$T/a.p" txfull); ad=$(field "$T/a.p" addba)
[ "${am:-0}" -ge 100 ] && ok "A-MSDU frames split by the station ($am)" || bad "A-MSDU count ${am:-none}, want >= 100"
[ "${tf:-0}" -ge 1 ] && ok "full TX queue held frames back (txfull=$tf)" || bad "txfull=${tf:-none}, want >= 1"
bl=$(field "$T/a.p" blocked); sc=$(field "$T/a.p" scanned); pk=$(field "$T/a.p" peak)
echo "  INFO  data queue: peak in flight=${pk:-none}, drain blocked with TX in flight=${bl:-none}, TX responses reclaimed ahead=${sc:-none}"
[ "${pk:-0}" -ge 9 ] && ok "more than the old 8 frames were in flight at once (peak=$pk)" || bad "peak in flight ${pk:-none}, want >= 9"
# How often the drain stalls depends on how fast the stack takes frames, so only the counter's presence is checked here; the reclaim itself is checked deterministically by the wlan-nic gate.
[ -n "$bl" ] && ok "diag counters blocked/scanned are reported (blocked=$bl)" || bad "blocked counter missing from /proc/wlan"
[ "${ad:-0}" -ge 1 ] && ok "station declined the ADDBA request ($ad)" || bad "addba=${ad:-none}, want >= 1"
# A decline sent into a full TX queue used to be dropped; the AP then never saw it (r1646).
dl=$(grep -ac 'fakeap: addba declined' "$f"); dd=$(field "$T/a.p" addbadef)
# With the 32-frame TX queue a decline meets a full queue only sometimes (addbadef was 0, 2 and 12 in
# different runs), so the deferral count is reported; the invariant checked below is that none is lost.
echo "  INFO  declines deferred because the TX queue was full: addbadef=${dd:-none}"
# A newer request replaces a decline that is still waiting for TX room (wlan_addba.fi), so the AP may miss
# at most as many declines as were deferred; the old code lost every decline that met a full queue.
[ "$dl" -ge 2 ] && [ $((${ad:-0} - dl)) -le "${dd:-0}" ] && ok "no ADDBA decline lost beyond the deferred ones ($dl/$ad, deferred $dd)" || bad "AP saw $dl declines for ${ad:-0} requests, deferred ${dd:-none}"

echo "-- B: control without AP retransmission: the loss must stall the download"
fb=$T/b.klar
count_ge "$fb" 'fakeap: lost' 1 "control: the AP really dropped a segment"
hasnot "$fb" "octets $BODY" "control: no complete download without retransmission"

echo "-- C: control with the old TX behaviour (wlnotxwait): frames are not held back"
fc=$T/c.klar
section "$fc" SUM END > "$T/c.p"
tc=$(field "$T/c.p" txfull)
[ "${tc:-x}" = "0" ] && ok "control: txfull stays 0 with wlnotxwait" || bad "control: txfull=${tc:-none}, want 0"

card_done
