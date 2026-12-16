#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

printf 'import uac.uac\nfn main() -> i32 {\n    return 0\n}\n' > "$T/k.fi"
"$FIRNC" --profile=kernel -c "$T/k.fi" -o "$T/k.o" 2> "$T/k.err" \
    && ok "lib compiles with --profile=kernel" \
    || { bad "lib does not compile with --profile=kernel"; head -5 "$T/k.err"; }
"$FIRNC" tools/uac/oracle.fi -o "$T/oracle" 2> "$T/o.err" \
    && ok "oracle builds" || { bad "oracle does not build"; head -10 "$T/o.err"; }

if [ -x "$T/oracle" ]; then
    timeout 60 "$T/oracle" > "$T/out.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out.txt")
    nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
    [ "$rc" = 0 ] && ok "oracle exits 0" || bad "oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "oracle: no FAIL line" || bad "oracle: $nbad FAIL lines"
    [ "$nok" -ge 19 ] && ok "oracle: $nok promises OK (>= 19)" || bad "oracle: only $nok OK (< 19)"
    pass=$((pass+nok))
fi

mutate() {
    local name=$1 expr=$2
    local L="$T/lib-$name"
    mkdir -p "$L/uac"
    for d in lib/*; do
        [ "$(basename "$d")" = uac ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    sed -e "$expr" lib/uac/uac.fi > "$L/uac/uac.fi"
    if cmp -s lib/uac/uac.fi "$L/uac/uac.fi"; then
        bad "control $name: the mutation did not change the file"
        return
    fi
    if ! FIRNLIB="$L" "$FIRNC" tools/uac/oracle.fi -o "$T/o-$name" 2>/dev/null; then
        bad "control $name: mutated oracle does not build"
        return
    fi
    local out nf rc
    out=$(timeout 20 "$T/o-$name" 2>&1)
    rc=$?
    nf=$(printf '%s\n' "$out" | grep -c '^FAIL')
    if [ "$nf" -gt 0 ] || [ "$rc" != 0 ]; then
        ok "control $name: oracle goes red (FAIL=$nf rc=$rc)"
    else
        bad "control $name: oracle stays green on a broken lib"
    fi
}
mutate desc_bounds 's/if len < 2 || at + len > total {/if false {/'
mutate pcm_tag     's/cg(r, alt_at(i) + A_TAG) == FORMAT_PCM/true/'
mutate dir_in      's/(addr \& EP_DIR_IN) != 0 || //'
mutate mps_fit     's/ \&\& alt_mps(r, i) >= pkt_bytes(r, i, hz)//'
mutate rate_fit    's/ \&\& alt_has_rate(r, i, hz)//'
mutate range_hi    's/hz <= cg(r, alt_at(i) + A_HI)/true/'
mutate pkt_frames  's/hz \* (n + 1)/hz * n/'
mutate vol_clamp   's/if p > 100 {/if false {/'
mutate vol_bias    's/(min_s16 ^ BIAS_S16)/min_s16/'
mutate fu_ctrl    's/cs(r, R_FU_CTRL, octets.ld8(cfg, at + 6))/cs(r, R_FU_CTRL, 0)/'
mutate fu_chan    's/chan = chan | octets.ld8/chan = chan \& octets.ld8/'
mutate alt_cap     's/if n >= MAX_ALT {/if n >= 1000 {/'

echo "uac: $pass promises, $fail errors"
[ "$fail" = 0 ]
