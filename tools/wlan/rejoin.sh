#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/rejoin.sh -- joins that fail again and again do not cost the card: an access point that ignores the station,
# one that gives no address, a wrong password.
#
# WHAT IT MEASURES: the driver leaves an access point in the order the firmware demands (lib/wlan/iwl_peer.fi) and sends
# only while it has air time (lib/wlan/iwl_session.fi), so the model firmware never asserts; loading the card again takes
# no new memory (kernel/drv/net/wlan/iwl/iwl_dma.fi).
# COUNTER-PROOF: the driver as it was on the HP until 12/2026. No leave, one time event per join: the model asserts and the
# card is loaded again and again. Fresh memory for every load: the free memory shrinks, in the end there is no adapter.
#
# Usage: bash tools/wlan/rejoin.sh     (heavy: 2 kernel builds, 7 QEMU boots, three at a time)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/wlan/libcard.sh
. tools/lib/mutant.sh
WORDS="iwlfhtest iwlfhbind"
DEAF="$WORDS fakenoauth"
NO_LEASE="$WORDS fakenodhcp"
ASSERT_ONCE="$WORDS iwlscanassert"
SCAN_ASSERT='fakefw: assert: scan while associated without a station'
QUEUE_ASSERT='fakefw: assert: station removed with frames in queue'
card_setup WLANREJOIN sh echo cat sleep

{
    echo 'echo ==START=='
    for ((i=0; i<14; i++)); do printf 'sleep 6\necho ==SNAP %s==\ncat /proc/wlan\ncat /proc/meminfo\n' "$i"; done
    echo 'echo ==END=='
} > "$T/s.sh"
image() { card_image "$1" "$T/s.sh" "/etc/wlan.conf=$T/$2.conf"; }
free_kb() { grep -aoE 'MemFree: +[0-9]+' "$1" | awk '{print $2}'; }
lost_kb() { free_kb "$1" | awk 'NR==1 {first=$1} {last=$1} END {print first-last}'; }

for n in deaf nolease assert olddeaf oldnolease oldassert; do image $n good; done
image wrong wrong

echo "-- the driver of today"
card_run deaf "$DEAF" & card_run nolease "$NO_LEASE" & card_run wrong "$WORDS" & wait
card_run assert "$ASSERT_ONCE"
count_ge "$T/deaf.klar" 'fakeap: auth ignored' 9 "deaf access point: three auth frames per join leave the card"
count_ge "$T/deaf.klar" 'auto retry rc -105' 3 "deaf access point: joins go on"
count_ge "$T/nolease.klar" 'auto retry rc -201' 3 "no address: joins go on"
count_ge "$T/wrong.klar" 'auto retry rc -108' 3 "wrong password: joins go on"
for n in deaf nolease wrong; do
    hasnot "$T/$n.klar" 'fakefw: assert' "$n: the firmware accepts every leave"
    hasnot "$T/$n.klar" 'wlan: firmware died' "$n: the card is never loaded again"
    has "$T/$n.klar" '==END==' "$n: system keeps running"
done
has "$T/assert.klar" 'wlan: card runs again' "an assert loads the card again"
has "$T/assert.klar" 'auto=up rc=0' "the link is up afterwards"
[ "$(lost_kb "$T/assert.klar")" = 0 ] && ok "loading the card again takes no memory" || bad "loading the card again took $(lost_kb "$T/assert.klar") kB"

echo "-- counter-proof: no leave, one time event per join, fresh memory for every load"
old_driver() { # tree
    mutant_tree "$1" kernel/drv/net/wlan/iwl/iwl_dma.fi take $'block_addr[block] = 0\n    block_pages[block] = 0' || return 1
    sed -i 's/^    r = queue_flush(o)$/    r = 0/
            s/^        r = mac_context(o, iwl_mvm_ctx.CTXT_MODIFY, false, 0)$/        r = 0/
            s/^    return mac_context(o, iwl_mvm_ctx.CTXT_MODIFY, false, 0)$/    return 0/' "$1/lib/wlan/iwl_peer.fi"
    sed -i 's/ \&\& ms_left(o) >= tu_to_ms(MIN_LEFT_TU)//
            s/^    if iwl_mvm_te.te_notif_ended(a) {$/    if false {/' "$1/lib/wlan/iwl_session.fi"
    [ "$(git -C "$1" diff --numstat -- lib/wlan | awk '{n+=$1} END {print n}')" = 5 ]
}
old_driver "$T/old" && ok "old driver restored" || bad "old driver restored"
(cd "$T/old" && card_kernel "$T/old.img") && ok "old driver builds" || bad "old driver builds"
git worktree remove --force "$T/old"
export CARD_KERNEL="$T/old.img"
card_run olddeaf "$DEAF" & card_run oldnolease "$NO_LEASE" & card_run oldassert "$ASSERT_ONCE" & wait
has "$T/olddeaf.klar" "$QUEUE_ASSERT" "deaf access point: unsent auth frames bring the firmware down"
has "$T/oldnolease.klar" "$SCAN_ASSERT" "no address: the next scan brings the firmware down"
for n in olddeaf oldnolease; do count_ge "$T/$n.klar" 'wlan: firmware died' 2 "$n: the card is loaded again and again"; done
[ "$(lost_kb "$T/oldassert.klar")" -gt 4000 ] && ok "one load takes $(lost_kb "$T/oldassert.klar") kB for good" || bad "one load took only $(lost_kb "$T/oldassert.klar") kB"
card_done
