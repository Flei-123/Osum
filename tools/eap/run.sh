#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/eap/run.sh -- host gate (seconds) for the 802.1X crypto: lib/crypto/des.fi against FIPS 46 / NIST
# vectors and lib/eap/mschapv2.fi against RFC 2759 9.2 + RFC 3079 3.5.3, a wrong password and malformed
# UTF-8, plus control runs with one broken rule each (every control must turn the gate red).
# EAP packet + EAP-MSCHAPv2 message layer against the model in tools/eap/msg_check.py.
# Then tools/eap/peer_gate.sh: the whole peer against hostapd's EAP server (needs hostapd).
# usage: bash tools/eap/run.sh        exit 0 = all OK
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
ok=0; bad=0
check() { if [ "$2" = "$3" ]; then echo "  OK    $1"; ok=$((ok+1)); else echo "  FAIL  $1: got '$2' want '$3'"; bad=$((bad+1)); fi; }

# RFC 2759 9.2 / RFC 3079 3.5.3 inputs.
AUTH=5B5D7C7D7B3F2F3E3C2C602132262628
PEER=21402324255E262A28295F2B3A337C7E
# hash, NT-Response, authenticator response, MPPE master key, MSK (client send | client receive)
RFC_HASH=44ebba8d5312b8d611474411f56989ae
RFC_NT=82309ecd8d708b5ea08faa3981cd83544233114a3d85d6df
RFC_AUTH=407a5589115fd0d6209f510fe9c04566932cda56
RFC_MASTER=fdece3717a8c838cb388e527ae3cdd31
# RFC 3079's SendStartKey128 is computed on the server side = the client's receive key.
RFC_SERVER_SEND=8b7cdc149b993a1ba118cb153f56dccb

# Prints "<pass> <fail>" for the oracle binary $1.
vectors() {
    local o=$1 p=0 f=0 r
    t() { if [ "$1" = "$2" ]; then p=$((p+1)); else f=$((f+1)); [ -n "${VERBOSE:-}" ] && echo "  FAIL  $3: got '$1' want '$2'" >&2; fi; }
    t "$($o des 133457799BBCDFF1 0123456789ABCDEF)" 85e813540f0ab405 "DES FIPS 46 worked example"
    t "$($o des 0000000000000000 0000000000000000)" 8ca64de9c1b123a7 "DES all-zero key and block"
    t "$($o des FFFFFFFFFFFFFFFF FFFFFFFFFFFFFFFF)" 7359b2163e4edc58 "DES all-one key and block"
    r=$($o chap User clientPass $AUTH $PEER)
    read -r h nt au mk msk <<< "$r"
    t "$h" $RFC_HASH "RFC 2759 PasswordHash"
    t "$nt" $RFC_NT "RFC 2759 NT-Response"
    t "$au" $RFC_AUTH "RFC 2759 AuthenticatorResponse (S=...)"
    t "$mk" $RFC_MASTER "RFC 3079 MasterKey"
    t "${msk:32:32}" $RFC_SERVER_SEND "RFC 3079 server send key = MSK second half"
    r=$($o chap User clientPasx $AUTH $PEER)
    read -r h2 nt2 au2 mk2 msk2 <<< "$r"
    t "$([ "$nt2" != "$RFC_NT" ] && [ "$au2" != "$RFC_AUTH" ] && [ "$mk2" != "$RFC_MASTER" ] && echo differ)" differ "wrong password: other NT-Response, S= and key"
    for pw in "Schüler-Kennwort" "日本語パス" "emoji😀pass"; do
        r=$($o chap User "$pw" $AUTH $PEER)
        t "${r%% *}" "$(python3 -I tools/eap/nthash_ref.py "$pw")" "non-ASCII password hash vs RFC 1320 reference ($pw)"
    done
    t "$($o chap User "$(printf 'bad\xff')" $AUTH $PEER)" FAIL "malformed UTF-8 password is refused"
    t "$($o chap User clientPass ${AUTH:0:30} $PEER)" FAIL "short challenge is refused"
    t "$($o eapbuild 0 0101000501)" 020000050101000501 "EAPOL EAP-Packet frame = version 2, type 0, length, body"
    t "$($o eapbuild 1 00)" 0201000100 "EAPOL-Start frame"
    t "$($o eapparse 02000001ff x)" "0 1" "EAPOL parse: EAP-Packet with 1 body octet"
    t "$($o eapparse 02000001ffaabb x)" "0 1" "EAPOL parse: trailing padding ignored"
    t "$($o eapparse 02000002ff x)" FAIL "EAPOL parse: body longer than the frame is refused"
    t "$($o eapparse 0201 x)" FAIL "EAPOL parse: header shorter than 4 octets is refused"
    r=$(python3 -I tools/eap/msg_check.py "$o" | tee "$o.msg" | tail -1)
    [ -n "${VERBOSE:-}" ] && grep '^  FAIL' "$o.msg" >&2
    [[ $r =~ pass=([0-9]+)\ fail=([0-9]+) ]] && { p=$((p+BASH_REMATCH[1])); f=$((f+BASH_REMATCH[2])); } || f=$((f+1))
    echo "$p $f"
}

build() { FIRNLIB="$1" $FIRNC tools/eap/oracle.fi -o "$2" 2> "$2.err"; }

echo "== eap: DES + MS-CHAPv2 against published vectors =="
if ! build "$PWD/lib" "$D/oracle"; then head -20 "$D/oracle.err"; echo "  FAIL  oracle does not build"; exit 1; fi
read -r p f <<< "$(VERBOSE=1 vectors "$D/oracle")"
check "all $((p+f)) vector checks pass" "$f" 0

echo "== controls: broken library copies must fail =="
mutate() { # name, file under lib/, sed expression
    mkdir -p "$D/m_$1"; cp -r lib "$D/m_$1/lib"
    sed -i "$3" "$D/m_$1/lib/$2"
    if cmp -s "lib/$2" "$D/m_$1/lib/$2"; then echo "  FAIL  control $1: mutation did not change the source"; bad=$((bad+1)); return; fi
    if ! build "$D/m_$1/lib" "$D/o_$1"; then echo "  FAIL  control $1 does not build"; head -5 "$D/o_$1.err"; bad=$((bad+1)); return; fi
    read -r p f <<< "$(vectors "$D/o_$1")"
    if [ "$f" -gt 0 ]; then echo "  OK    control $1: caught ($f checks red)"; ok=$((ok+1)); else echo "  FAIL  control $1: broken library still passed"; bad=$((bad+1)); fi
}
mutate sbox crypto/des.fi '0,/^    14, 4, 13, 1/s//    14, 4, 13, 2/'
mutate key7 crypto/des.fi 's/\& 127) << 1)/\& 63) << 1)/'
mutate shifts crypto/des.fi 's/^    1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1$/    1, 2, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1/'
mutate magic eap/mschapv2.fi 's/Magic server to client signing constant/Magic server to client signing constanT/'
mutate msk_order eap/mschapv2.fi 's/asymmetric_start_key(master16, out32 + 16, false, false)/asymmetric_start_key(master16, out32 + 16, true, false)/'
mutate utf16 eap/mschapv2.fi 's/rt.st8(out, \*at + 1, ((unit >> 8) \& 255) as u8)/rt.st8(out, *at + 1, 0 as u8)/'
mutate eaplen eap/packet.fi 's/if len < HEADER_LEN || len > n { return false }/if len < HEADER_LEN { return false }/'
mutate eapollen eap/eapol.fi 's/if blen > n - HEADER_LEN { return false }/if false { return false }/'
mutate eapolver eap/eapol.fi 's/^const EAPOL_VERSION: u64 = 2/const EAPOL_VERSION: u64 = 1/'
mutate valuesize eap/mschapv2msg.fi 's/if octets.ld8(p, 4) != CHALLENGE_LEN as u64 { return false }//'
mutate earlyok eap/mschapv2msg.fi 's/    return diff == 0/    return (diff \& 255) == 0 || i > 0/'
mutate respvalue eap/mschapv2msg.fi 's/octets.st8(out, 4, RESPONSE_VALUE_LEN as u64)/octets.st8(out, 4, 48)/'
mutate pad eap/mschapv2.fi 's/^const SHS_PAD2_OCTET: u8 = 242/const SHS_PAD2_OCTET: u8 = 0/'
# eapd's credentials file: fields, server pin, trust-on-first-use append.
if bash tools/eap/conf_gate.sh; then ok=$((ok+1)); else bad=$((bad+1)); fi
# The full peer (TLS tunnel, PEAP/TTLS) against a real EAP server.
if bash tools/eap/peer_gate.sh; then ok=$((ok+1)); else bad=$((bad+1)); fi
echo "EAP: $ok ok, $bad bad"
[ "$bad" -eq 0 ]
