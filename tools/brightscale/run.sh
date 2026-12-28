#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/brightscale/run.sh -- quick settings, on-screen display and Settings show the same brightness number.
# Host only: the scale itself (oracle.fi), one floor in kernel and programs, and no second scale beside it.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

echo "== the scale =="
if "$FIRNC" tools/brightscale/oracle.fi -o "$T/oracle" 2> "$T/err"; then
    while read -r verdict name; do [ "$verdict" = OK ] && ok "$name" || bad "$name"; done < <("$T/oracle")
    [ "$pass" -ge 7 ] || bad "only $pass oracle rows"
else
    bad "the oracle does not build"; head -10 "$T/err"
fi

echo "== one floor =="
number() { grep -oE "^const $2: u64 = [0-9]+" "$1" | grep -oE '[0-9]+$'; }
kernel_floor=$(number kernel/pwr/blchain/blbase.fi MIN_PCT)
floor=$(number lib/shell/hwcaps.fi BRIGHT_MIN_PCT)
floor_k=$(number lib/shell/hwcaps.fi BRIGHT_MIN_K)
per_percent=$(number lib/shell/hwcaps.fi BRIGHT_K_PER_PCT)
[ -n "$floor" ] && [ "$floor" = "$kernel_floor" ] && ok "slider and Fn keys end at the same level ($floor %)" || bad "floors differ: kernel '$kernel_floor', programs '$floor'"
[ "$floor_k" = $((floor * per_percent)) ] && ok "the floor in kernel units matches ($floor_k)" || bad "BRIGHT_MIN_K $floor_k is not $floor %"

echo "== everyone uses it =="
for f in kernel/user/qspanel/qplevels.fi kernel/user/taskbar/tbosd.fi kernel/user/settingsd.fi kernel/user/settings/setbright.fi; do
    grep -aq 'brightscale\.' "$f" && ok "$f uses brightscale" || bad "$f has its own brightness scale"
done
grep -aq 'slider_readout(setids.K_DSP_BR, 0, 100, true)' kernel/user/settings/setbright.fi && ok "Settings reads 0..100 like the quick settings" || bad "Settings shows another range"
grep -aq 'setbright.follow()' kernel/user/settings/setpoll.fi && ok "the open Settings page follows Fn keys and quick settings" || bad "the open Settings page does not follow the level"
grep -aq 'bright: bool = qplevels.follow_brightness()' kernel/user/qs.fi && ok "the open quick settings follow Fn keys and Settings" || bad "the open quick settings do not follow the level"
own=$(grep -rlaE 'BRIGHT_M(IN|AX)_(K|PCT)' kernel/user lib --include=*.fi | grep -v 'lib/shell/hwcaps.fi\|lib/shell/brightscale.fi\|taskbar/tbosd.fi')
[ -z "$own" ] && ok "no second conversion of the range" || bad "own conversion in: $own"

echo "BRIGHTSCALE: $pass ok, $fail fail"
[ "$fail" = 0 ]
