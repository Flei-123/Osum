#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/ops.sh -- device operations of the 8265 over a loopback transport (lib/wlan/iwl_ops.fi and the modules next
# to it: contexts, scan, station, keys, TX/RX framing) and the auth/assoc/EAPOL frames of lib/wlan/mgmt.fi, both
# against Python references.
#
# Usage: bash tools/wlan/ops.sh        (about 30 s)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/wlan/libmutant.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== ops: 8265 device operations =="
lib_judge tools/wlan/ops.fi tools/wlan/ops.py
lib_mutants tools/wlan/ops.fi tools/wlan/ops.py <<'EOF'
s/(\*r).ht = (\*c).ht \&\& (\*c).ht_nss >= 1/(*r).ht = false/@HT AP gets no HT rate table@iwl_rs.fi
s/const DOWN_AFTER_BAD: u64 = 2/const DOWN_AFTER_BAD: u64 = 99/@failed TX never steps the rate down@iwl_rs.fi
s/const UP_AFTER_GOOD: u64 = 16/const UP_AFTER_GOOD: u64 = 99999/@clean TX never steps the rate up@iwl_rs.fi
s/offset = 1 + (id \& 3)/offset = 0/@group key offset@iwl_ops.fi
s/t.flags = t.flags | iwl_mvm_tx.TX_FLG_SEQ_CTL/t.flags = t.flags/@management frames without SEQ_CTL@iwl_tx.fi
s/const KEY_INFO_M2: u64 = 0x010A/const KEY_INFO_M2: u64 = 0x010B/@message 2 key info@mgmt.fi
s/octets.st8(out, 81 + i, mic\[i as usize\] as u64)/octets.st8(out, 82 + i, mic[i as usize] as u64)/@MIC position@mgmt.fi
s/octets.st16(out, 26, 1)/octets.st16(out, 26, 2)/@auth sequence number@mgmt.fi
s/t.rate, iwl_card.STA_AP, t.sec,/t.rate, iwl_card.STA_AUX, t.sec,/@TX station id@iwl_tx.fi
s/pn\[(5 - i) as usize\]/pn[i as usize]/@software TX packet number byte order@iwl_tx.fi
s/const OFF_STATUS: u64 = 36/const OFF_STATUS: u64 = 38/@TX response status offset@iwl_txresp.fi
s/(\*o).rssi = 0 - (best as i64)/(*o).rssi = (best as i64)/@RSSI sign@iwl_rx.fi
s/ \&\& fw_uid + 1 != (\*o).scan_uid//@scan complete uid off by one from the firmware@iwl_scan.fi
s/if fw_uid != (\*o).scan_uid \&\& fw_uid + 1 != (\*o).scan_uid { return }//@scan complete uid not checked@iwl_scan.fi
s/    (\*o).fail_step = step/    (*o).fail_step = 0/@failed setup step not recorded@iwl_card.fi
s/    if iwl_card.step_done(o, step) { return 0 }//@setup retry resends finished steps@iwl_ops.fi
s/if !(\*o).lq_sent || !(\*o).ptk_set { return false }/if !(*o).lq_sent { return false }/@station rate before the pairwise key@iwl_tx.fi
s/return frame.art(fcv) == frame.KIND_DATA \&\& sealed/return frame.art(fcv) == frame.KIND_DATA/@station rate for unsealed data@iwl_tx.fi
s/sta_rate_ok(o, fcv, protected || seal)/sta_rate_ok(o, fcv, protected)/@Q_HWC sealed data keeps the fixed 6M rate@iwl_tx.fi
s/        t.rate = 0$/        t.rate = 1/@station rate frames carry no fixed rate@iwl_tx.fi
s/    (\*o).lq_sent = true/    (*o).lq_sent = false/@LQ_CMD marks the station as rate controlled@iwl_peer.fi
s/    (\*o).rssi_fresh = false/    (*o).rssi_fresh = true/@one PHY notification serves several frames@iwl_rx.fi
s/    if (\*o).rssi_fresh {$/    if true {/@frame without a PHY notification keeps an older RSSI@iwl_rx.fi
s/    while k < 2 {$/    while k < 3 {/@third energy field counts as a chain: weak frames floor at its value@iwl_rx.fi
s/    r = quota(o, iwl_mvm_ctx.mvm_id_color(iwl_card.BIND_ID, 0), iwl_mvm_ctx.QUOTA_MAX)/    r = 0/@association omits TIME_QUOTA_CMD@iwl_peer.fi
s/    r = power_device(o)/    r = 0/@association omits POWER_TABLE_CMD@iwl_peer.fi
s/    r = power_mac(o)/    r = 0/@association omits MAC_PM_POWER_TABLE@iwl_peer.fi
s/mvm_rx_chain(PHY_CHAINS, 1, 2)/mvm_rx_chain(PHY_CHAINS, 1, 1)/@PHY_CONTEXT falls back to 1 active RX chain@iwl_ops.fi
EOF
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
