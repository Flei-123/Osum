#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/net/blackhole.sh -- gate for the TCP PMTU black-hole fallback in lib/net/tcp_out.fi:
# host build of tools/net/blackhole.fi, plus a counter-check build without the fallback that must fail.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== blackhole: TCP falls back to a small MSS when big segments vanish =="
if $FIRNC tools/net/blackhole.fi -o "$D/bh" 2> "$D/err"; then ok "tools/net/blackhole.fi builds"; else bad "build"; head -20 "$D/err"; fi
if [ -x "$D/bh" ] && "$D/bh" > "$D/out"; then ok "resent segment shrinks to the fallback MSS"; else bad "fallback (exit $?)"; fi
mkdir -p "$D/m/net"; cp -r lib/. "$D/m/"
sed -i 's/let _lowered: bool = tcp.mss_lower(t, c, tcp.BLACKHOLE_MSS + 40)/let _lowered: bool = false/' "$D/m/net/tcp_out.fi"
if FIRNLIB="$D/m" $FIRNC tools/net/blackhole.fi -o "$D/mm" 2> /dev/null && ! "$D/mm" > /dev/null 2>&1; then ok "mutant caught: no fallback"; else bad "mutant NOT caught: no fallback"; fi
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
