#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host part of the hwfeat gate: lib/hwfeat oracle, the independent Python journal encoder, source mutants.
# Expects pass/fail counters, ok/bad helpers and $D from run.sh.
. tools/lib/firnenv.sh

stage_lib() {
    rm -rf "$1"; mkdir -p "$1"; cp -r lib/. "$1/"
}

build_oracle() { # libdir out
    FIRNLIB="$1" "$FIRNC" tools/hwfeat/oracle.fi -o "$2" 2> "$D/oracle-build.err"
}

host_oracle() {
    if build_oracle "$(pwd)/lib" "$D/oracle.bin"; then ok "oracle builds against lib/hwfeat"; else bad "oracle build"; head -20 "$D/oracle-build.err"; return; fi
    "$D/oracle.bin" > "$D/oracle.out" 2>&1
    pass=$((pass + $(grep -c '^  OK' "$D/oracle.out"))); fail=$((fail + $(grep -c '^  FAIL' "$D/oracle.out")))
    grep '^  FAIL' "$D/oracle.out"
}

# The Firn encoder and the Python encoder must produce the same bytes for the same fields.
host_cross_check() {
    sed -n '/^RENDER-BEGIN$/,/^RENDER-END$/p' "$D/oracle.out" | sed '1d;$d' > "$D/oracle.jrn"
    python3 -I tools/hwfeat/journal.py make 0123456789abcdef 0000000100000044 321 7 "$D/python.jrn"
    cmp -s "$D/oracle.jrn" "$D/python.jrn" && ok "Firn and Python journal encoders agree byte for byte" || bad "journal encoders differ"
    [ "$(python3 -I tools/hwfeat/journal.py show "$D/oracle.jrn")" = "hw=0123456789abcdef state=0000000100000044 why=00000321 seq=7" ] \
        && ok "Python parser reads the Firn journal" || bad "Python parser rejects the Firn journal"
}

# mutant <file under lib> <sed expr> <description>: the oracle must go red
mutant() {
    stage_lib "$D/mut"
    sed -i "$2" "$D/mut/$1"
    if cmp -s "lib/$1" "$D/mut/$1"; then bad "mutant did not change the source: $3"; return; fi
    if build_oracle "$D/mut" "$D/mut.bin" && ! "$D/mut.bin" > /dev/null 2>&1; then
        ok "mutant caught: $3"
    else
        bad "mutant survived: $3"
    fi
}

host_mutants() {
    mutant hwfeat/featstate.fi 's/^const STRIKE_LIMIT: u64 = 2/const STRIKE_LIMIT: u64 = 3/' "three strikes instead of two"
    mutant hwfeat/featstate.fi 's/    if armed(st) == 0 || clean_flag(st) {/    if armed(st) == 0 {/' "clean shutdown still blamed"
    mutant hwfeat/featstate.fi 's/        out = add_strike(out, blamed - 1)/        out = out/' "previous boot never blamed"
    mutant hwfeat/featstate.fi 's/        if ((candidates >> i) \& 1) != 0 \&\& !confirmed(st, i) \&\& !banned(st, i) {/        if ((candidates >> i) \& 1) != 0 \&\& !confirmed(st, i) {/' "banned feature is armed again"
    mutant hwfeat/featjrn.fi 's/    if value_at(src, at, (&l_sum\[0\]) as u64, 8) != fnv32(src, BODY_LEN) {/    if false {/' "journal checksum ignored"
    mutant hwfeat/featjrn.fi 's/    if n != JRN_LEN || /    if /' "journal length ignored"
}

# `nowdt` used to be baked into live-stick boot menus (f63e554a9) and reached an installed HP: no watchdog, so a hang
# ended in a dead machine. No generator or shipped boot configuration may carry the word again.
host_no_nowdt() {
    local hits
    hits=$(grep -rIlw nowdt tools/usbimg tools/bootconf tools/bootloader assets kernel/user 2>/dev/null)
    [ -z "$hits" ] && ok "no boot menu generator or shipped boot config carries nowdt" || bad "nowdt in: $hits"
}
