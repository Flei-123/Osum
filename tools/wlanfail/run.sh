#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlanfail/run.sh -- host gate (seconds) for the Wi-Fi failure reason: the enum and its tokens
# (lib/wlanfail/reason.fi), the layer mappings (join result, MSCHAPv2 E= code, server certificate verdict),
# the evidence rule for "wrong password" and the readers of /proc/wlan + /run/eapd.status (view.fi),
# plus controls: a broken library copy must turn a check red. exit 0 = all OK
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT

build() { FIRNLIB="$1" $FIRNC tools/wlanfail/oracle.fi -o "$2" 2> "$2.err"; }

# Prints "<pass> <fail>" for the oracle $1.
checks() {
    local o=$1 p=0 f=0 n
    t() { if [ "$1" = "$2" ]; then p=$((p+1)); else f=$((f+1)); [ -n "${VERBOSE:-}" ] && echo "  FAIL  $3: got '$1' want '$2'" >&2; fi; }
    # the token table round-trips and is unique
    local seen=""
    for n in $(seq 0 27); do
        tok=$($o token $n)
        t "$([ "$n" = 0 ] && echo 0 || $o from "$tok")" "$n" "token $n round-trips"
        seen="$seen $tok"
    done
    t "$(echo $seen | tr ' ' '\n' | sort -u | wc -l)" 28 "28 distinct tokens"
    t "$($o token 99)" internal "unknown reason value prints as internal"
    t "$($o from "")" 0 "empty text is no reason"
    # values the EAP peer's FAIL_* codes already used
    t "$($o token 1)" eap-tls "reason 1 = TLS failure"
    t "$($o token 10)" cert-unknown "reason 10 = first contact"
    t "$($o token 2)" eap-password "reason 2 = MSCHAPv2 691"
    t "$($o token 6)" cert-pin-mismatch "reason 6 = pin mismatch"
    t "$($o token 27)" eap-identity "reason 27 = refused at the outer identity"
    # MSCHAPv2 E= codes
    t "$($o mschap 691)" 2 "E=691 wrong user or password"
    t "$($o mschap 648)" 7 "E=648 password expired"
    t "$($o mschap 647)" 8 "E=647 account disabled"
    t "$($o mschap 646)" 16 "E=646 restricted logon hours"
    t "$($o mschap 649)" 16 "E=649 no dial-in permission"
    t "$($o mschap 999)" 5 "unknown E= code is a plain rejection"
    # join results: 102 no net, 105 auth timeout, 106 assoc timeout, 107 M1, 108 M3, 111 rejected, 112 auth denied,
    # 113 assoc denied, 114 keys, 116 EAP timeout, 117 EAP failed
    t "$($o join 102 0)" 17 "no network"
    t "$($o join 105 0)" 18 "auth timeout"
    t "$($o join 112 0)" 19 "auth denied"
    t "$($o join 106 0)" 20 "assoc timeout"
    t "$($o join 113 0)" 21 "assoc denied"
    t "$($o join 107 0)" 26 "no message 1 is NOT a wrong passphrase"
    t "$($o join 108 0)" 22 "message 3 missing = 4-way handshake failed"
    t "$($o join 111 0)" 22 "handshake rejected"
    t "$($o join 116 0)" 15 "EAP timeout = no RADIUS answer"
    t "$($o join 117 0)" 5 "EAP failed without a cause"
    t "$($o join 117 6)" 6 "EAP failed with the supplicant's cause (pin mismatch)"
    t "$($o join 117 2)" 2 "EAP failed with 691"
    t "$($o join 117 27)" 27 "EAP refused right after the identity"
    t "$($o join 104 0)" 25 "internal join errors are internal"
    # server certificate verdicts: 2 expired, 3 not yet, 4 name, 5 unknown issuer, 7 not CA, 11 clock, 1 parse
    t "$($o x509 2)" 13 "expired"
    t "$($o x509 3)" 14 "not yet valid = clock"
    t "$($o x509 11)" 14 "clock verdict"
    t "$($o x509 4)" 12 "wrong name"
    t "$($o x509 5)" 11 "unknown issuer"
    t "$($o x509 7)" 11 "not a CA"
    t "$($o x509 1)" 1 "unparsable certificate = plain TLS failure"
    # "wrong password" only on evidence
    t "$($o cred 2 1)" 1 "691 is evidence"
    t "$($o cred 22 0)" 1 "failed 4-way handshake on a PSK network is evidence"
    t "$($o cred 22 1)" 0 "failed 4-way handshake on an enterprise network is not"
    for n in 1 5 6 9 10 11 12 13 14 15 17 18 19 20 21 23 24 25 26 27; do
        t "$($o cred $n 0)" 0 "reason $n is not a wrong password"
    done
    # readers
    t "$($o proc 'auto=retry rc=-108 tries=2 driver=bound fail=handshake-failed status=17')" "22 17" "proc: reason + status"
    t "$($o proc 'auto=up rc=0 tries=1 driver=bound')" "0 0" "proc: nothing failed"
    t "$($o proc 'auto=retry rc=-1 fail=eap-password')" "2 0" "proc: token at the end of the line"
    t "$($o proc 'auto=retry rc=-1 failx=eap-password')" "0 0" "proc: only the exact key counts"
    t "$($o proc 'auto=retry rc=-1 xfail=eap-password')" "0 0" "proc: a longer key ending in fail does not count"
    t "$($o proc $'auto=up rc=0\nconn ssid=x fail=eap-password status=9\n')" "0 0" "proc: the SSID cannot forge a reason"
    t "$($o link $'auto=up rc=0\nconn rssi=-62 ssid=HTL inn 5=x\nstack wired=1\n')" "rssi=-62 ssid=HTL inn 5=x" "conn: signal and a name with spaces"
    t "$($o link 'conn ssid=OrientFake')" "rssi=0 ssid=OrientFake" "conn: signal not measured"
    t "$($o link $'auto=off rc=0\nxconn ssid=a\n')" none "conn: only a line that starts with conn"
    t "$($o link 'conn ssid=0123456789012345678901234567890123456789')" "rssi=0 ssid=01234567890123456789012345678901" "conn: name capped at 32 bytes"
    PIN=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
    t "$($o eap "failed cert-unknown server=$PIN"$'\n'"subject=radius.htl.test"$'\n'"issuer=HTL CA"$'\n'"valid=1700000000-1800000000"$'\n'"offered=4,25")" \
        "10 ok=0 pin=$PIN subject=radius.htl.test issuer=HTL valid=1700000000-1800000000 method=0 offered=4,25" "eapd.status: certificate details"
    t "$($o eap "ok server=$PIN"$'\n'"method=25")" "0 ok=1 pin=$PIN subject= issuer= valid=0-0 method=25 offered=" "eapd.status: ok line"
    t "$($o eap "failed eap-password")" "2 ok=0 pin=- subject= issuer= valid=0-0 method=0 offered=" "eapd.status: failure without certificate"
    t "$($o eap "failed cert-unknown server=abc")" "10 ok=0 pin=- subject= issuer= valid=0-0 method=0 offered=" "eapd.status: a short fingerprint is dropped"
    t "$($o eap "garbage")" refused "eapd.status: garbage refused"
    echo "$p $f"
}

echo "== wlanfail: enum, mappings, evidence rule, readers =="
if ! build "$PWD/lib" "$D/oracle"; then head -20 "$D/oracle.err"; echo "  FAIL  oracle does not build"; exit 1; fi
read -r p f <<< "$(VERBOSE=1 checks "$D/oracle")"
echo "  $p checks pass, $f fail"
bad=$f; ok=0

echo "== controls: broken library copies must fail =="
mutate() { # name, file under lib/, sed expression
    mkdir -p "$D/m_$1"; cp -r lib "$D/m_$1/lib"
    sed -i "$3" "$D/m_$1/lib/$2"
    if cmp -s "lib/$2" "$D/m_$1/lib/$2"; then echo "  FAIL  control $1: mutation did not change the source"; bad=$((bad+1)); return; fi
    if ! build "$D/m_$1/lib" "$D/o_$1"; then echo "  FAIL  control $1 does not build"; head -5 "$D/o_$1.err"; bad=$((bad+1)); return; fi
    read -r p f <<< "$(checks "$D/o_$1")"
    if [ "$f" -gt 0 ]; then echo "  OK    control $1: caught ($f checks red)"; ok=$((ok+1)); else echo "  FAIL  control $1: broken library still passed"; bad=$((bad+1)); fi
}
mutate m1_is_psk wlan/joinreason.fi 's/rc == join.J_M1_TIMEOUT { return reason.R_HANDSHAKE_NO_START }/rc == join.J_M1_TIMEOUT { return reason.R_HANDSHAKE_FAILED }/'
mutate pwd_everything wlanfail/reason.fi 's/return reason == R_HANDSHAKE_FAILED \&\& !enterprise/return reason == R_HANDSHAKE_FAILED/'
mutate e648 wlanfail/reason.fi 's/MSCHAP_PASSWORD_EXPIRED { return R_EAP_PASSWORD_EXPIRED }/MSCHAP_PASSWORD_EXPIRED { return R_EAP_PASSWORD }/'
mutate eapcause wlan/joinreason.fi 's/if eap_reason != reason.R_NONE { return eap_reason }//'
mutate tokenorder wlanfail/reason.fi 's/none\\0eap-tls\\0/none\\0eap-tlS\\0/'
mutate clock eap/certreason.fi 's/verdict == x509.V_NOT_YET || verdict == x509.V_CLOCK/verdict == x509.V_NOT_YET/'
mutate procexact wlanfail/view.fi 's/(i == 0 || byte(t, i - 1) == CHAR_SPACE/(true || byte(t, i - 1) == CHAR_SPACE/'
mutate connsign wlanfail/view.fi 's/(\*v).rssi = 0 - number_at(line, r + 1, size) as i64/(*v).rssi = number_at(line, r + 1, size) as i64/'
mutate autoline wlanfail/view.fi 's/find_value(t, end, at, key, key_len, len)/find_value(t, n, at, key, key_len, len)/; s/if value >= end { return n }/if value >= n { return n }/'
mutate pinlen wlanfail/view.fi 's/len == PIN_HEX_LEN {/len > 0 {/'
echo "wlanfail: $((p+0)) checks, controls $ok ok, $bad bad"
[ "$bad" -eq 0 ]
