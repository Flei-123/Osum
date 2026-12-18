#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/eap/conf_gate.sh -- host check (seconds) of eapd's credentials file /etc/wlan.eap
# (kernel/app/eapd/eapconf.fi): fields, the `pin` line (lib/eap/certpin.fi) and the trust-on-first-use
# append, plus refusals of broken lines. Called by tools/eap/run.sh; exit 0 = all OK.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
ok=0; bad=0
check() { if [ "$2" = "$3" ]; then echo "  OK    $1"; ok=$((ok+1)); else echo "  FAIL  $1: got '$2' want '$3'"; bad=$((bad+1)); fi; }

echo "== eapd credentials file (/etc/wlan.eap) =="
# eapd imports its modules as eapd.*, relative to the program's folder: build the oracle next to a copy.
mkdir -p "$D/src/eapd" && cp kernel/app/eapd/*.fi "$D/src/eapd/" && cp tools/eap/conf_oracle.fi "$D/src/"
if ! FIRNLIB="${EAP_CONF_LIB:-$PWD/lib}" $FIRNC "$D/src/conf_oracle.fi" -o "$D/conf" 2> "$D/conf.err"; then
    head -20 "$D/conf.err"; echo "  FAIL  conf oracle does not build"; exit 1
fi
PIN=$(printf 'radius cert' | sha256sum | cut -c1-64)
printf 'method ttls\nidentity alice@htl.test\npassword Sch00l pass\nanonymous anonymous@htl.test' > "$D/wlan.eap"
check "fields load, no pin yet" "$("$D/conf" load "$D/wlan.eap")" "ok ttls alice@htl.test pin=-"
check "TOFU append" "$("$D/conf" pin "$D/wlan.eap" "$PIN")" "pinned"
check "pin read back" "$("$D/conf" load "$D/wlan.eap")" "ok ttls alice@htl.test pin=$PIN"
check "password line kept" "$(grep -c '^password Sch00l pass$' "$D/wlan.eap")" "1"
check "file ends with the pin line" "$(tail -n 1 "$D/wlan.eap")" "pin $PIN"
printf 'method peap\nidentity bob\npassword x\npin %s\n' "${PIN^^}" > "$D/upper.eap"
check "upper-case pin accepted" "$("$D/conf" load "$D/upper.eap")" "ok peap bob pin=$PIN"
printf 'method peap\nidentity bob\npassword x\npin %s\n' "${PIN:0:63}" > "$D/short.eap"
check "63-digit pin refused" "$("$D/conf" load "$D/short.eap")" "refused"
printf 'method peap\nidentity bob\npassword x\npin %s0\n' "$PIN" > "$D/long.eap"
check "65-digit pin refused" "$("$D/conf" load "$D/long.eap")" "refused"
printf 'method peap\nidentity bob\npassword x\npin %sg\n' "${PIN:0:63}" > "$D/nonhex.eap"
check "non-hex pin refused" "$("$D/conf" load "$D/nonhex.eap")" "refused"
printf 'method peap\npassword x\n' > "$D/noid.eap"
check "file without identity refused" "$("$D/conf" load "$D/noid.eap")" "refused"
check "missing file refused" "$("$D/conf" load "$D/none.eap")" "refused"
printf 'method peap\nidentity bob\npassword x\ntrust none\n' > "$D/none.trust"
check "trust none line accepted" "$("$D/conf" load "$D/none.trust")" "ok peap bob trust=none pin=-"
printf 'method auto\nidentity bob\npassword x\ntrust first\n' > "$D/first.trust"
check "method auto + trust first accepted" "$("$D/conf" load "$D/first.trust")" "ok auto bob trust=first pin=-"
printf 'identity bob\npassword x\n' > "$D/default.eap"
check "no method line = automatic, no trust line = ask" "$("$D/conf" load "$D/default.eap")" "ok auto bob pin=-"
printf 'method peap\nidentity bob\npassword x\ntrust anything\n' > "$D/bad.trust"
check "unknown trust policy refused" "$("$D/conf" load "$D/bad.trust")" "refused"
printf 'method ttls\nidentity bob\npassword x\ninner mschapv2\n' > "$D/chap.eap"
check "inner mschapv2 accepted" "$("$D/conf" load "$D/chap.eap")" "ok ttls bob inner=mschapv2 pin=-"
printf 'method ttls\nidentity bob\npassword x\ninner pap\n' > "$D/pap.eap"
check "inner pap accepted" "$("$D/conf" load "$D/pap.eap")" "ok ttls bob pin=-"
printf 'method ttls\nidentity bob\npassword x\ninner chap\n' > "$D/badinner.eap"
check "unknown inner method refused" "$("$D/conf" load "$D/badinner.eap")" "refused"

# Controls: a broken library copy must turn this gate red (run with CONF_CONTROL=1 set by itself).
if [ -z "${CONF_CONTROL:-}" ]; then
    echo "== controls: broken certpin copies must fail =="
    control() { # name, sed expression on lib/eap/certpin.fi
        mkdir -p "$D/m_$1"; cp -r lib "$D/m_$1/lib"; sed -i "$2" "$D/m_$1/lib/eap/certpin.fi"
        if cmp -s lib/eap/certpin.fi "$D/m_$1/lib/eap/certpin.fi"; then
            echo "  FAIL  control $1: mutation did not change the source"; bad=$((bad+1)); return
        fi
        if CONF_CONTROL=1 EAP_CONF_LIB="$D/m_$1/lib" bash tools/eap/conf_gate.sh > "$D/m_$1.txt" 2>&1; then
            echo "  FAIL  control $1: broken library still passed"; bad=$((bad+1))
        else
            echo "  OK    control $1: caught"; ok=$((ok+1))
        fi
    }
    control pinlen 's/    if n != PIN_HEX_LEN { return false }//'
    control lownibble 's/hex_char(b \& NIBBLE_MASK)/hex_char(b \& 7)/'
fi
echo "EAP conf: $ok ok, $bad bad"
[ "$bad" -eq 0 ]
