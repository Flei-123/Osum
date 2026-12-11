#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host part of the ipts gate: lib/ipts against the Python model, kernel constant parity, mutants.
# Expects: pass/fail counters, ok/bad helpers and $D (scratch dir) from run.sh.
. tools/lib/firnenv.sh

stage_lib() {
    rm -rf "$1"; mkdir -p "$1"; cp -r lib/. "$1/"
}

build_oracle() { # libdir out
    FIRNLIB="$1" "$FIRNC" tools/ipts/oracle.fi -o "$2" 2> "$D/build.err"
}

mutant() { # file-under-lib/ipts sed-expr description
    stage_lib "$D/mut"
    sed -i "$2" "$D/mut/ipts/$1"
    if cmp -s "lib/ipts/$1" "$D/mut/ipts/$1"; then bad "mutant did not change the source: $3"; return; fi
    if build_oracle "$D/mut" "$D/mut.bin" && ! python3 -I tools/ipts/oracle.py "$D/mut.bin" > /dev/null 2>&1; then
        ok "mutant caught: $3"
    else
        bad "mutant survived: $3"
    fi
}

host_oracle() {
    if build_oracle "$(pwd)/lib" "$D/oracle.bin"; then ok "tools/ipts/oracle.fi builds against lib/ipts"; else bad "oracle build"; head -20 "$D/build.err"; return; fi
    python3 -I tools/ipts/oracle.py "$D/oracle.bin" > "$D/oracle.out" 2>&1
    pass=$((pass + $(grep -c '^  OK' "$D/oracle.out"))); fail=$((fail + $(grep -c '^  FAIL' "$D/oracle.out")))
    grep -v '^  OK' "$D/oracle.out"
}

# The finger records go straight into k_input_touch: the numbers must be the ones drvinput checks.
host_constants() {
    local pair
    for pair in "TOUCH_TIP TOUCH_TIP" "TOUCH_FLUSH TOUCH_FLUSH" "TOUCH_PALM TOUCH_PALM" "PRESSURE_SHIFT PRESSURE_SHIFT" "MAX_SLOTS MAX_SLOTS" "COORD_MAX MAX_COORD"; do
        set -- $pair
        local l k
        l=$(grep -m1 "^const $1: u64" lib/ipts/iptstrack.fi | sed 's/^const [A-Z_]*:/const X:/')
        k=$(grep -m1 "^const $2: u64" kernel/bus/drvinput.fi | sed 's/^const [A-Z_]*:/const X:/')
        if [ -n "$k" ] && [ "$k" = "$l" ]; then ok "$1 equals kernel/bus/drvinput.fi"; else bad "$1 differs from drvinput ($l | $k)"; fi
    done
}

host_mutants() {
    mutant iptsframe.fi 's/if depth > MAX_DEPTH {/if depth > 99 {/' "HID frame nesting not limited"
    mutant iptsframe.fi 's/if size < FRAME_HDR || at + size > end {/if size < FRAME_HDR {/' "HID frame size not bounded"
    mutant iptsframe.fi 's/if at + SUB_HDR + size > end {/if at + SUB_HDR + size > end + 5000 {/' "report frame size not bounded"
    mutant iptsframe.fi 's/FRAME_HEATMAP: u64 = 0x01/FRAME_HEATMAP: u64 = 0x03/' "heatmap HID frame not recognised"
    mutant iptsframe.fi 's/FRAME_METADATA: u64 = 0x02/FRAME_METADATA: u64 = 0x04/' "metadata HID frame not recognised"
    mutant iptsheat.fi 's/var v: u64 = hi - raw/var v: u64 = raw - lo/' "heatmap not inverted"
    mutant iptsheat.fi 's/if dim_z_max == 0 {/if false {/' "z_max 0 not mapped to 255"
    mutant iptsheat.fi 's/if span != SIGNAL_MAX {/if false {/' "z range not rescaled"
    mutant iptsheat.fi 's/if cells == 0 || size < cells {/if cells == 0 {/' "short heatmap data accepted"
    mutant iptsheat.fi 's/return dim_rows <= MAX_ROWS \&\& dim_cols <= MAX_COLS/return true/' "oversized grid accepted"
    mutant iptsheat.fi 's/(bits \& F32_MAGNITUDE) != 0/true/' "negative zero counts as inverted axis"
    mutant iptsheat.fi 's/meta_inv_y = is_negative(thcmem.ld32(p, META_YY))/meta_inv_y = is_negative(thcmem.ld32(p, META_XX))/' "y inversion read from the x transform"
    mutant iptsheat.fi 's/var attempt: u64 = 0/var attempt: u64 = 1/' "metadata with report id byte not read"
    mutant iptsdetect.fi 's/ACTIVATION: u64 = 24/ACTIVATION: u64 = 8/' "activation level too low"
    mutant iptsdetect.fi 's/DEACTIVATION: u64 = 20/DEACTIVATION: u64 = 40/' "deactivation level too high"
    mutant iptsdetect.fi 's/MERGE_DEPTH: u64 = 20/MERGE_DEPTH: u64 = 0/' "shallow humps never merged"
    mutant iptsdetect.fi 's/MERGE_DEPTH: u64 = 20/MERGE_DEPTH: u64 = 200/' "adjacent fingers merged"
    mutant iptsdetect.fi 's/MIN_AREA: u64 = 2/MIN_AREA: u64 = 1/' "single hot cell is a contact"
    mutant iptsdetect.fi 's/PALM_AREA: u64 = 36/PALM_AREA: u64 = 400/' "palm area limit too high"
    mutant iptsdetect.fi 's/PALM_SPAN: u64 = 8/PALM_SPAN: u64 = 80/' "palm span limit too high"
    mutant iptsdetect.fi 's/if span_r > span {/if false {/' "palm span ignores rows"
    mutant iptsdetect.fi 's/if n > best_n {/if n >= best_n {/' "idle level tie goes to the higher value"
    mutant iptsdetect.fi 's/(vn == v \&\& n < c)/(vn == v)/' "plateau cells point at each other"
    mutant iptsdetect.fi 's/- deact + 1)/- deact)/' "weights lose the border cells"
    mutant iptsdetect.fi 's/g_swx\[g as usize\] \* FIXED_ONE/g_swx[g as usize] * 128/' "centroid scale wrong"
    mutant iptsdetect.fi 's/g_swx\[g as usize\] = g_swx\[g as usize\] + w \* col/g_swx[g as usize] = g_swx[g as usize] + w * row/' "x centroid uses the row"
    mutant iptstrack.fi 's/MATCH_DIST: u64 = 3 \* FIXED_ONE/MATCH_DIST: u64 = 30 * FIXED_ONE/' "match distance far too large"
    mutant iptstrack.fi 's/MATCH_DIST: u64 = 3 \* FIXED_ONE/MATCH_DIST: u64 = 1 * FIXED_ONE/' "match distance below the finger speed"
    mutant iptstrack.fi 's/LIFT_GRACE: u64 = 1/LIFT_GRACE: u64 = 0/' "no flicker grace"
    mutant iptstrack.fi 's/LIFT_GRACE: u64 = 1/LIFT_GRACE: u64 = 3/' "lift delayed too long"
    mutant iptstrack.fi 's/PALM_ZONE: u64 = 8 \* FIXED_ONE/PALM_ZONE: u64 = 0 * FIXED_ONE/' "no palm zone"
    mutant iptstrack.fi 's/PALM_ZONE: u64 = 8 \* FIXED_ONE/PALM_ZONE: u64 = 80 * FIXED_ONE/' "palm zone covers the panel"
    mutant iptstrack.fi 's/if s_state\[s as usize\] == LIFTED {/if false {/' "lifted slot never freed"
    mutant iptstrack.fi 's/s_state\[s as usize\] = LIFTED/s_state[s as usize] = FREE/' "lifted slot reused in the same frame"
    mutant iptstrack.fi 's/out = COORD_MAX - out/out = out/' "axis inversion ignored"
    mutant iptstrack.fi 's/(cells - 1) \* FIXED_ONE/cells * FIXED_ONE/' "x scaled by the cell count instead of the last cell"
    mutant iptstrack.fi 's/PRESSURE_PER_LEVEL: u64 = 257/PRESSURE_PER_LEVEL: u64 = 256/' "pressure scale cannot reach 65535"
    mutant iptstrack.fi 's/if iptsdetect.cand_palm(k) != 0 {/if false {/' "palm flag of a contact lost"
}
