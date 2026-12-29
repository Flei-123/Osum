#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/leave.sh -- the native Intel driver leaves an access point in the order of Linux and keeps its air time
# while it authenticates (lib/wlan/iwl_peer.fi, lib/wlan/iwl_session.fi).
#
# WHY: a MAC context left associated without its station kills the 8265 firmware on the next scan, a queue closed with
# frames in it as well. On the HP that was one reload of the card every 96 s while the router had no answers.
# WHAT IT MEASURES: every command of a leave and of a renewed session protection, byte by byte against the Linux layout.
# COUNTER-PROOFS: one mutant per step of the leave and per rule of the session protection.
#
# Usage: bash tools/wlan/leave.sh        (about 20 s)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/wlan/libmutant.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== leave: leaving an access point, session protection =="
lib_judge tools/wlan/leave.fi tools/wlan/leave.py
lib_mutants tools/wlan/leave.fi tools/wlan/leave.py <<'EOF'
s/^    return iwl_peer.remove(o)$/    return 0/@taking the keys back does not leave@iwl_ops.fi
s/^        r = mac_context(o, iwl_mvm_ctx.CTXT_MODIFY, false, 0)$/        r = 0/@the station goes while the MAC context is associated@iwl_peer.fi
s/^        r = quota(o, iwl_mvm_ctx.CTXT_INVALID, 0)$/        r = 0/@the quota stays@iwl_peer.fi
s/^    r = queue_flush(o)$/    r = 0/@the queue closes with frames in it@iwl_peer.fi
s/^    return mac_context(o, iwl_mvm_ctx.CTXT_MODIFY, false, 0)$/    return 0/@the BSSID stays@iwl_peer.fi
s/^    forget(o)$//@the state survives a leave@iwl_peer.fi
s/^const DUMP_TX_FIFO_FLUSH: u64 = 2$/const DUMP_TX_FIFO_FLUSH: u64 = 1/@flush control value@iwl_mvm_txq.fi
s/ \&\& ms_left(o) >= tu_to_ms(MIN_LEFT_TU)//@an event is never replaced@iwl_session.fi
s/^    if iwl_mvm_te.te_notif_ended(a) {$/    if false {/@the end notification is ignored@iwl_session.fi
s/ || iwl_mvm_te.te_notif_uid(a) != (\*o).te_uid//@notifications of other events count@iwl_session.fi
s/ || octets.ld32(a, iwl_buf.HDR + 20) == 0$//@an unscheduled event counts as running@iwl_mvm_te.fi
s/^    octets.st32(a, h + 8, uid)$/    octets.st32(a, h + 8, 0)/@the removal does not name the event@iwl_mvm_te.fi
EOF
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
