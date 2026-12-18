#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host part of the pcil1ss gate: lib/pcie/l1ss against the Python model, then mutants.
# Expects: pass/fail counters, ok/bad helpers and $D (scratch dir) from run.sh.
. tools/lib/firnenv.sh

stage_lib() {
    rm -rf "$1"; mkdir -p "$1"; cp -r lib/. "$1/"
}

build_oracle() { # libdir out
    FIRNLIB="$1" "$FIRNC" tools/pcil1ss/oracle.fi -o "$2" 2> "$D/build.err"
}

mutant() { # sed-expr description
    stage_lib "$D/mut"
    sed -i "$1" "$D/mut/pcie/l1ss.fi"
    if cmp -s lib/pcie/l1ss.fi "$D/mut/pcie/l1ss.fi"; then bad "mutant did not change the source: $2"; return; fi
    if build_oracle "$D/mut" "$D/mut.bin" && ! python3 -I tools/pcil1ss/oracle.py "$D/mut.bin" > /dev/null 2>&1; then
        ok "mutant caught: $2"
    else
        bad "mutant survived: $2"
    fi
}

host_oracle() {
    if build_oracle "$(pwd)/lib" "$D/oracle.bin"; then ok "tools/pcil1ss/oracle.fi builds against lib/pcie/l1ss"; else bad "oracle build"; head -20 "$D/build.err"; return; fi
    python3 -I tools/pcil1ss/oracle.py "$D/oracle.bin" > "$D/oracle.out" 2>&1
    pass=$((pass + $(grep -c '^  OK' "$D/oracle.out"))); fail=$((fail + $(grep -c '^  FAIL' "$D/oracle.out")))
    grep -v '^  OK' "$D/oracle.out"
}

host_mutants() {
    mutant 's/THRESHOLD_BASE_US: u64 = 2 + 4/THRESHOLD_BASE_US: u64 = 2 + 3/' "threshold base time too short"
    mutant 's/if c > p {/if c < p {/' "common mode takes the smaller end"
    mutant 's/if power_on_us(parent_cap) > power_on_us(child_cap) {/if power_on_us(parent_cap) < power_on_us(child_cap) {/' "T_POWER_ON takes the faster end"
    mutant 's/if !ltr_on || pwron_reserved(parent_cap)/if pwron_reserved(parent_cap)/' "L1.2 without LTR"
    mutant 's/ || pwron_reserved(child_cap) {/ {/' "reserved child T_POWER_ON scale accepted"
    mutant 's/PWRON_US_SCALE1: u64 = 10/PWRON_US_SCALE1: u64 = 8/' "T_POWER_ON scale 1 unit"
    mutant 's/CTL1_THR_SCALE_SHIFT: u64 = 29/CTL1_THR_SCALE_SHIFT: u64 = 28/' "threshold scale field position"
    mutant 's/CTL1_THR_VALUE_SHIFT: u64 = 16/CTL1_THR_VALUE_SHIFT: u64 = 17/' "threshold value field position"
    mutant 's/CTL1_CM_SHIFT: u64 = 8/CTL1_CM_SHIFT: u64 = 9/' "common mode field position"
    mutant 's/CTL2_PWRON_VALUE_SHIFT: u64 = 3/CTL2_PWRON_VALUE_SHIFT: u64 = 2/' "T_POWER_ON value field position"
    mutant 's/    if is_parent {/    if true {/' "common mode written to the child end too"
    mutant 's/THR_SCALE_STEP_BITS: u64 = 5/THR_SCALE_STEP_BITS: u64 = 4/' "threshold scale step"
    mutant 's/L12_BITS: u64 = CTL1_PCIPM_L12 | CTL1_ASPM_L12/L12_BITS: u64 = CTL1_ASPM_L12/' "PCI-PM L1.2 not treated as L1.2"
    mutant 's/CAP_PWRON_VALUE_SHIFT: u64 = 19/CAP_PWRON_VALUE_SHIFT: u64 = 18/' "capability T_POWER_ON value position"
    mutant 's/return m | CTL1_CM_MASK/return m/' "common mode bits not owned by the parent"
    mutant 's/CTL1_THR_MASK: u64 = (0x3FF << 16) | (7 << 29)/CTL1_THR_MASK: u64 = (0x3FF << 16)/' "threshold scale bits not owned"
    mutant 's/if value > THR_VALUE_MAX {/if false {/' "threshold value not saturated"
}
