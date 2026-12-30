#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/join.sh -- the whole way into a WPA2 network over the device seam (lib/wlan/join.fi, dhcp_link.fi):
# order of the firmware commands, frames of the handshake, DHCP, access points that answer late or never.
#
# Usage: bash tools/wlan/join.sh        (about 30 s)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/wlan/libmutant.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== join: scan, auth, assoc, WPA2 handshake, DHCP over the device seam =="
lib_judge tools/wlan/join.fi tools/wlan/join.py
lib_mutants tools/wlan/join.fi tools/wlan/join.py <<'EOF'
s/if (\*j).last_status != 0 {/if (*j).last_status != 99 {/@auth refusal ignored@join.fi
s/const AKM_PSK: u64 = 2/const AKM_PSK: u64 = 6/@wrong AKM@join.fi
s/mgmt.auth_build(tx_addr(j), (&mac\[0\]) as u64, bssid)/mgmt.auth_build(tx_addr(j), bssid, (\&mac[0]) as u64)/@auth addresses swapped@join.fi
s/if attempt > 0 \&\& macsel.auth_again(g, o) < 0 { return J_PEER }//@further auth frames without air time@join.fi
s/request_frame(o, sa, bssid, xid, (\*lease).ip, (\*lease).server)/request_frame(o, sa, bssid, xid, 0, (*lease).server)/@DHCP request without offered address@dhcp_link.fi
s/if dh.xid != xid { return false }/if false { return false }/@DHCP xid ignored@dhcp_link.fi
s/if want_offer { return kind == llc.D_OFFER }/if want_offer { return true }/@DHCP offer kind unchecked while selecting@dhcp_link.fi
s/return kind == llc.D_ACK || kind == llc.D_NAK/return true/@DHCP stale Offer accepted while requesting@dhcp_link.fi
s/let deadline: u64 = join.frame_deadline(j, ROUND_MS)/let deadline: u64 = 0/@DHCP rounds ignore the wall clock@dhcp_link.fi
s/if l < 4 || (l % 4) != 0 { return 0 }/if l != 4 { return 0 }/@DHCP address option with two addresses dropped@llc.fi
EOF
lib_judge tools/wlan/framewait.fi -
lib_mutants tools/wlan/framewait.fi - <<'EOF'
/^fn frame_expired/,/^}/s/return now_ms(j) >= deadline/return tries >= limit/@frame wait ignores the wall clock@join.fi
/^fn frame_deadline/,/^}/s/return t + span_ms/return t/@frame wait deadline without its span@join.fi
EOF
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
