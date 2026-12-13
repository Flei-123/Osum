#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host gate for the task manager GPU page model (kernel/user/tmgpumodel.fi) and the RC6 busy math
# (lib/gpu/intel/rc6util.fi). Mutants must turn the oracle red (counter-proof).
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

# tmgpumodel lives beside the user programs, so the oracle sees it through a library overlay.
make_lib() {
    local dir=$1 src=$2 d
    mkdir -p "$dir"
    for d in lib/*; do
        ln -s "$ROOT/$d" "$dir/$(basename "$d")"
    done
    cp "$src" "$dir/tmgpumodel.fi"
}

# The RC6 math is a lib module, so a mutant of it replaces the lib/gpu symlink by a patched copy.
make_lib_rc6() {
    local dir=$1 src=$2
    make_lib "$dir" kernel/user/tmgpumodel.fi
    rm "$dir/gpu"
    cp -r "$ROOT/lib/gpu" "$dir/gpu"
    cp "$src" "$dir/gpu/intel/rc6util.fi"
}

run_model() {
    local name=$1 model=$2 rc nbad nok
    FIRNLIB="$T/$name-lib" "$FIRNC" tools/tmgpu/model.fi -o "$T/$name" 2> "$T/$name.err" || { echo build-failed; head -5 "$T/$name.err"; return 2; }
    "$T/$name" > "$T/$name.txt" 2>&1
    rc=$?
    nbad=$(grep -c '^FAIL' "$T/$name.txt")
    nok=$(grep -c '^OK' "$T/$name.txt")
    [ "$rc" = 0 ] && [ "$nbad" = 0 ] && [ "$nok" -ge 20 ] && return 0
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/$name.txt"
    return 1
}

make_lib "$T/real-lib" kernel/user/tmgpumodel.fi
if run_model real real; then
    ok "model oracle: $(grep -c '^OK' "$T/real.txt") promises OK, no FAIL"
    pass=$((pass+$(grep -c '^OK' "$T/real.txt")))
else
    bad "model oracle is red on the real model"
fi

# Counter-proof: a model that shows a ratio bar for every memory, and one that never derives the kind, must fail.
mutate() {
    local name=$1 expr=$2
    cp kernel/user/tmgpumodel.fi "$T/$name.fi"
    sed -i "$expr" "$T/$name.fi"
    if cmp -s kernel/user/tmgpumodel.fi "$T/$name.fi"; then
        bad "mutant $name does not change the model"
        return
    fi
    make_lib "$T/$name-lib" "$T/$name.fi"
    if run_model "$name" "$name" > /dev/null 2>&1; then
        bad "mutant $name survives (oracle stays green)"
    else
        ok "mutant $name is caught"
    fi
}
mutate fb_ratio 's/if mem == MEM_DEDICATED \&\& total != NA \&\& total > 0 {/if total != NA \&\& total > 0 {/'
mutate no_derive 's/    if mem_kind != NA {/    if false {/'
mutate rate_reset 's/ || frames < last_frames//'
mutate display_reset 's/ || dt_ms == 0 || us < last_us {/ || dt_ms == 0 {/'
mutate display_unit 's/(us - last_us) \/ dt_ms/(us - last_us) \/ (dt_ms * 10)/'
mutate load_fallback 's/    return display_pm/    return NA/'
mutate engine_clamp 's/(busy - last_busy) \* PER_MILLE \/ (samples - last_samples)/(busy - last_busy) * PER_MILLE \/ (samples + last_samples)/'
mutate frame_time_div 's/(us - last_us) \/ (n - last_n) \/ US_PER_TENTH_MS/(us - last_us) \/ n \/ US_PER_TENTH_MS/'
mutate shared_ratio 's/    if limit != NA \&\& limit > 0 {/    if false {/'
mutate shared_limit 's/ram_bytes \/ SHARED_RAM_DIVISOR/ram_bytes/'

mutate_rc6() {
    local name=$1 expr=$2
    cp lib/gpu/intel/rc6util.fi "$T/$name.fi"
    sed -i "$expr" "$T/$name.fi"
    if cmp -s lib/gpu/intel/rc6util.fi "$T/$name.fi"; then
        bad "mutant $name does not change rc6util"
        return
    fi
    make_lib_rc6 "$T/$name-lib" "$T/$name.fi"
    if run_model "$name" "$name" > /dev/null 2>&1; then
        bad "mutant $name survives (oracle stays green)"
    else
        ok "mutant $name is caught"
    fi
}
mutate_rc6 frozen_is_busy 's/    if delta_ticks == 0 {/    if false {/'

printf 'tmgpu: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
