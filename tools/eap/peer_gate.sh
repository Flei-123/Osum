#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/eap/peer_gate.sh -- the lib/eap peer (PEAPv0/MSCHAPv2, TTLS/PAP over lib/tls memio, automatic
# method, trust-on-first-use prompt, cert reasons) against hostapd's integrated EAP server and scripted
# fake servers via tools/eap/radius_relay.py, plus control runs
# with one broken rule each (every control must turn the relay red). Needs /usr/sbin/hostapd
# and openssl. Called by tools/eap/run.sh; exit 0 = all OK.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
ok=0; bad=0

command -v hostapd >/dev/null || { echo "  FAIL  hostapd missing (apt install hostapd)"; exit 1; }
mkdir -p "$D/certs" && bash tools/eap/make_certs.sh "$D/certs"
build() { FIRNLIB="$1" $FIRNC tools/eap/peer_oracle.fi -o "$2" 2> "$2.err"; }

echo "== eap peer: PEAP/TTLS against hostapd =="
if ! build "$PWD/lib" "$D/peer"; then head -20 "$D/peer.err"; echo "  FAIL  peer oracle does not build"; exit 1; fi
if python3 tools/eap/radius_relay.py "$D/peer" "$D/certs"; then ok=$((ok+1)); else bad=$((bad+1)); fi

echo "== controls: broken library copies must fail against hostapd =="
mutate() { # name, file under lib/, sed expression
    mkdir -p "$D/m_$1"; cp -r lib "$D/m_$1/lib"
    sed -i "$3" "$D/m_$1/lib/$2"
    if cmp -s "lib/$2" "$D/m_$1/lib/$2"; then echo "  FAIL  control $1: mutation did not change the source"; bad=$((bad+1)); return; fi
    if ! build "$D/m_$1/lib" "$D/o_$1"; then echo "  FAIL  control $1 does not build"; head -5 "$D/o_$1.err"; bad=$((bad+1)); return; fi
    local red
    red=$(python3 tools/eap/radius_relay.py "$D/o_$1" "$D/certs" | grep -c '^  FAIL')
    if [ "$red" -gt 0 ]; then echo "  OK    control $1: caught ($red cases red)"; ok=$((ok+1)); else echo "  FAIL  control $1: broken library still passed"; bad=$((bad+1)); fi
}
mutate seed tls/memio.fi 's/(&seed\[0\]) as u64, 2 \* RANDOM_LEN, out, n)/(\&seed[0]) as u64, RANDOM_LEN, out, n)/'
mutate noverify tls/tls.fi 's/if (\*t).verify != x509.V_OK \&\& enforce {/if (*t).verify != x509.V_OK \&\& false {/'
mutate nomore eap/tlsframe.fi 's/    if flags \& FLAG_MORE != 0 { return IN_MORE }//'
mutate result eap/peap.fi 's/answer = RESULT_SUCCESS }/answer = RESULT_FAILURE }/'
mutate pwcode eap/ttls.fi 's/^const AVP_USER_PASSWORD: u64 = 2/const AVP_USER_PASSWORD: u64 = 3/'
mutate earlysuccess eap/peer.fi 's/    if !tunnel_done(p) { return failed(p, FAIL_PROTOCOL) }//'
mutate fullheader eap/peap.fi 's/rt.buf_push_bytes(out, (\&reply\[packet.HEADER_LEN\]) as u64, rlen - packet.HEADER_LEN)/rt.buf_push_bytes(out, (\&reply[0]) as u64, rlen)/'
mutate chalabel eap/peer.fi 's/"ttls challenge"/"ttls challengE"/'
mutate chapattr eap/ttlschap.fi 's/^const MS_ATTR_CHAP2_RESPONSE: u64 = 25/const MS_ATTR_CHAP2_RESPONSE: u64 = 24/'
mutate label eap/peer.fi 's/"ttls keying material"/"ttls keying materiaL"/'
mutate nopin eap/peer.fi 's/    if !server_trusted(p) { return false }//'
mutate noadopt eap/peer.fi 's/^        (\*p).method = kind$/        (*p).method = (*p).method/'
mutate noask eap/peer.fi 's/if !(\*p).ask_unknown || (\*p).verify { return true }/if true { return true }/'
mutate naksingle eap/peer.fi 's/(&ours\[0\]) as u64, 2, out, PACKET_CAP/(\&ours[0]) as u64, 1, out, PACKET_CAP/'
mutate nonomethod eap/peer.fi 's/return failed(p, reason.R_EAP_NO_METHOD)/return failed(p, FAIL_REJECTED)/'
mutate certname eap/certreason.fi 's/return reason.R_CERT_NAME/return reason.R_CERT_UNTRUSTED/'
mutate certclock eap/certreason.fi 's/verdict == x509.V_NOT_YET || verdict == x509.V_CLOCK/verdict == x509.V_CLOCK/'
echo "EAP peer: $ok ok, $bad bad"
[ "$bad" -eq 0 ]
