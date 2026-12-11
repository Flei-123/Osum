#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== join: scan, auth, assoc, WPA2 handshake, DHCP over the device seam =="
if $FIRNC tools/wlan/join.fi -o "$D/join" 2> "$D/err"; then ok "tools/wlan/join.fi builds"; else bad "build"; head -20 "$D/err"; echo "RESULT pass=$pass fail=$fail"; exit 1; fi
python3 -I tools/wlan/join.py "$D/join" > "$D/out"; grep -v '^  OK' "$D/out"
n=$(grep -c '^  OK' "$D/out"); f=$(grep -c '^  FAIL' "$D/out")
pass=$((pass+n)); fail=$((fail+f))
mut() {
    rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib/. "$D/m/"
    sed -i "$1" "$D/m/wlan/$3"
    if cmp -s "lib/wlan/$3" "$D/m/wlan/$3"; then bad "mutant did not change source: $2"; return; fi
    if FIRNLIB="$D/m" $FIRNC tools/wlan/join.fi -o "$D/mm" 2> /dev/null && ! python3 -I tools/wlan/join.py "$D/mm" > /dev/null 2>&1; then ok "mutant caught: $2"; else bad "mutant NOT caught: $2"; fi
}
mut 's/if (\*j).last_status != 0 {\n        connect.auth_angenommen/XX/;0,/if (\*j).last_status != 0 {/s//if (*j).last_status != 99 {/' "auth refusal ignored" join.fi
mut 's/const AKM_PSK: u64 = 2/const AKM_PSK: u64 = 6/' "wrong AKM" join.fi
mut 's/mgmt.auth_build(tx_addr(j), (&mac\[0\]) as u64, bssid)/mgmt.auth_build(tx_addr(j), bssid, (\&mac[0]) as u64)/' "auth addresses swapped" join.fi
mut 's/request_frame(o, sa, bssid, xid, (\*lease).ip, (\*lease).server)/request_frame(o, sa, bssid, xid, 0, (*lease).server)/' "DHCP request without offered address" dhcp_link.fi
mut 's/if dh.xid != xid { return false }/if false { return false }/' "DHCP xid ignored" dhcp_link.fi
mut 's/if want_offer { return kind == llc.D_OFFER }/if want_offer { return true }/' "DHCP offer kind unchecked while selecting" dhcp_link.fi
mut 's/return kind == llc.D_ACK || kind == llc.D_NAK/return true/' "DHCP stale Offer accepted while requesting" dhcp_link.fi
mut 's/let deadline: u64 = join.frame_deadline(j, ROUND_MS)/let deadline: u64 = 0/' "DHCP rounds ignore the wall clock" dhcp_link.fi
mutl() {
    rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib/. "$D/m/"
    sed -i "$1" "$D/m/wlan/llc.fi"
    if cmp -s lib/wlan/llc.fi "$D/m/wlan/llc.fi"; then bad "mutant did not change source: $2"; return; fi
    if FIRNLIB="$D/m" $FIRNC tools/wlan/join.fi -o "$D/mm" 2> /dev/null && ! python3 -I tools/wlan/join.py "$D/mm" > /dev/null 2>&1; then ok "mutant caught: $2"; else bad "mutant NOT caught: $2"; fi
}
mutl 's/if l < 4 || (l % 4) != 0 { return 0 }/if l != 4 { return 0 }/' "DHCP address option with two addresses dropped"
if $FIRNC tools/wlan/framewait.fi -o "$D/fw" 2> "$D/fwerr" && "$D/fw"; then ok "frame waits follow the wall clock and fall back to poll counts"; else bad "frame wait deadline (rc=$?)"; head -5 "$D/fwerr"; fi
mutw() {
    rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib/. "$D/m/"
    sed -i "$1" "$D/m/wlan/join.fi"
    if cmp -s lib/wlan/join.fi "$D/m/wlan/join.fi"; then bad "mutant did not change source: $2"; return; fi
    if FIRNLIB="$D/m" $FIRNC tools/wlan/framewait.fi -o "$D/mw" 2> /dev/null && ! "$D/mw" > /dev/null 2>&1; then ok "mutant caught: $2"; else bad "mutant NOT caught: $2"; fi
}
mutw '/^fn frame_expired/,/^}/s/return now_ms(j) >= deadline/return tries >= limit/' "frame wait ignores the wall clock"
mutw '/^fn frame_deadline/,/^}/s/return t + span_ms/return t/' "frame wait deadline without its span"
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
