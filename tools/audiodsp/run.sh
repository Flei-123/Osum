#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/audiodsp/run.sh -- sample-rate converter of the audio mixer (lib/audiodsp): THD+N, aliasing and passband
# flatness on the host against the old linear path, mutation controls, and the mixer wiring.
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

build_cli() { # <library dir> <output>
    FIRNLIB="$1" "$FIRNC" tools/audiodsp/resamp_cli.fi -o "$2" 2> "$T/build.err"
}

if build_cli "$ROOT/lib" "$T/cli"; then
    python3 -I tools/audiodsp/measure.py "$T/cli" "$T" --check > "$T/out.txt" 2>&1
    sed -n 's/^FAIL /  FAIL  measure: /p; s/^OK   /  OK    measure: /p' "$T/out.txt"
    grep -q '^FAIL' "$T/out.txt" && fail=$((fail+1)) || pass=$((pass+1))
else
    bad "resampler driver does not build"; head -10 "$T/build.err"
fi

mutate() { # <name> <sed expression> <file below lib/audiodsp>
    local name=$1 expr=$2 file=$3
    local L="$T/lib-$name"
    mkdir -p "$L"
    for d in lib/*; do
        [ "$(basename "$d")" = audiodsp ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    mkdir "$L/audiodsp"
    cp lib/audiodsp/*.fi "$L/audiodsp/"
    sed -i -e "$expr" "$L/audiodsp/$file"
    if cmp -s "lib/audiodsp/$file" "$L/audiodsp/$file"; then
        bad "control $name: the mutation did not change the file"
        return
    fi
    if ! build_cli "$L" "$T/m-$name"; then
        bad "control $name: mutated driver does not build"
        return
    fi
    python3 -I tools/audiodsp/measure.py "$T/m-$name" "$T" --check > "$T/m-$name.txt" 2>&1
    local nf
    nf=$(grep -c '^FAIL' "$T/m-$name.txt")
    [ "$nf" -gt 0 ] && ok "control $name: measurement goes red ($nf FAIL)" || bad "control $name: measurement stays green"
}
mutate nonorm   's/round_div(acc_l, sum)/round_div(acc_l, sum + 2000)/; s/round_div(acc_r, sum)/round_div(acc_r, sum + 2000)/' resamp.fi
mutate nointerp 's/((t \& INTERP_MASK) as i64)/(0 as i64)/' resamp.fi
mutate notaps   's/^const HALF_TAPS: u64 = 24/const HALF_TAPS: u64 = 3/' resamp.fi
mutate nostretch 's/if step < STEP_ONE {/if true {/' resamp.fi

# Float -> 16-bit conversion (lib/audiodsp/quant.fi) against the old truncation.
if FIRNLIB="$ROOT/lib" "$FIRNC" tools/audiodsp/quant_cli.fi -o "$T/quant" 2> "$T/qbuild.err"; then
    python3 -I tools/audiodsp/measure_quant.py "$T/quant" "$T" --check > "$T/q.txt" 2>&1
    sed -n 's/^FAIL /  FAIL  quant: /p; s/^OK   /  OK    quant: /p' "$T/q.txt"
    grep -q '^FAIL' "$T/q.txt" && fail=$((fail+1)) || pass=$((pass+1))
else
    bad "quantiser driver does not build"; head -10 "$T/qbuild.err"
fi
mutate_quant() { # <name> <sed expression>
    local name=$1 expr=$2
    local L="$T/qlib-$name"
    mkdir -p "$L"
    for d in lib/*; do
        [ "$(basename "$d")" = audiodsp ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    mkdir "$L/audiodsp"
    cp lib/audiodsp/*.fi "$L/audiodsp/"
    sed -i -e "$expr" "$L/audiodsp/quant.fi"
    cmp -s lib/audiodsp/quant.fi "$L/audiodsp/quant.fi" && { bad "control $name: the mutation did not change the file"; return; }
    FIRNLIB="$L" "$FIRNC" tools/audiodsp/quant_cli.fi -o "$T/qm-$name" 2> /dev/null || { bad "control $name: does not build"; return; }
    python3 -I tools/audiodsp/measure_quant.py "$T/qm-$name" "$T" --check > "$T/qm-$name.txt" 2>&1
    local nf
    nf=$(grep -c '^FAIL' "$T/qm-$name.txt")
    [ "$nf" -gt 0 ] && ok "control $name: measurement goes red ($nf FAIL)" || bad "control $name: measurement stays green"
}
mutate_quant nodither 's/ + next_noise() - next_noise())/)/'

# Wiring: the mixer must call the converter only for streams whose rate differs from the device.
grep -q 'resamp.frame' kernel/drv/snd/mix.fi && ok "mix.fi uses the polyphase converter" || bad "mix.fi does not call resamp.frame"
grep -q 'lerp' kernel/drv/snd/mix.fi && bad "mix.fi still has the linear interpolation" || ok "mix.fi has no linear interpolation left"

grep -q 'quant.f32_to_s16' kernel/app/pulsed/paconv.fi && ok "the sound server converts float with the dithering quantiser" || bad "paconv.fi does not use quant.f32_to_s16"

printf 'audiodsp: %d ok, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
