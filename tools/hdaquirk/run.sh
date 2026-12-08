#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hdaquirk/run.sh -- HD-audio quirk table (lib/hdaquirk): plan oracle on the host, negative controls
# (mutated table must turn the oracle red) and the driver wiring. The QEMU side is in tools/audioproc.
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

if "$FIRNC" tools/hdaquirk/oracle.fi -o "$T/oracle" 2> "$T/o.err"; then
    "$T/oracle" > "$T/out.txt" 2>&1
    nok=$(grep -c '^OK' "$T/out.txt")
    nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
    [ "$nbad" = 0 ] && [ "$nok" -ge 15 ] && ok "oracle: $nok promises OK, no FAIL" || bad "oracle: ok=$nok fail=$nbad"
else
    bad "oracle does not build"; head -10 "$T/o.err"
fi

mutate() {
    local name=$1 expr=$2
    local L="$T/lib-$name"
    mkdir -p "$L/hdaquirk"
    for d in lib/*; do
        [ "$(basename "$d")" = hdaquirk ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    sed -e "$expr" lib/hdaquirk/quirktab.fi > "$L/hdaquirk/quirktab.fi"
    if cmp -s lib/hdaquirk/quirktab.fi "$L/hdaquirk/quirktab.fi"; then
        bad "control $name: the mutation did not change the file"
        return
    fi
    if ! FIRNLIB="$L" "$FIRNC" tools/hdaquirk/oracle.fi -o "$T/o-$name" 2> /dev/null; then
        bad "control $name: mutated oracle does not build"
        return
    fi
    local nf
    nf=$("$T/o-$name" 2>&1 | grep -c '^FAIL')
    [ "$nf" -gt 0 ] && ok "control $name: oracle goes red ($nf FAIL)" || bad "control $name: oracle stays green on a broken table"
}
mutate wrongid     's/^const ID_ALC274: u64 = 0x10ec0274/const ID_ALC274: u64 = 0x10ec0275/'
mutate nouaj       's/^const UAJ_VREF_BY_VERB: u64 = 0x0018/const UAJ_VREF_BY_VERB: u64 = 0x0000/'
mutate wrongcoef   's/^const COEF_UAJ_VREF: u64 = 0x6b/const COEF_UAJ_VREF: u64 = 0x6a/'
mutate anydevice   's/if (id \& 0xFFFF) != ANY \&\& (id \& 0xFFFF) != (codec_id \& 0xFFFF) {/if false {/'
mutate keepdepop   's/if hp_pin == 0 {/if false {/'
mutate nosubsys    's/return want == ANY || want == have/return true/'
mutate norowmask   's/plan_mask = plan_mask | (1 << r)/plan_mask = plan_mask/'

grep -q 'quirktab.plan_build' kernel/drv/snd/hda/hda.fi kernel/drv/snd/hda/hdacore/*.fi \
    && ok "the driver builds its quirk plan from the table" || bad "hda.fi no longer calls quirktab.plan_build"
grep -q 'apply_quirks(state)' kernel/drv/snd/hda/hda.fi kernel/drv/snd/hda/hdacore/*.fi \
    && ok "the driver applies quirks before the output path" || bad "hda.fi does not call apply_quirks"

echo "hdaquirk: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
