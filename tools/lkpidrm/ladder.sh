#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpidrm: DRM measuring ladders (drmcore, i915, amdgpu) against the hash-pinned Linux 6.12.101 tree.
# Usage: ladder.sh [ladder...] (default: all three). LKPIDRM_MEASURE=1 prints the numbers and skips the ratchet checks.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin LKPIDRM
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
LADDERS=("$@"); [ ${#LADDERS[@]} -gt 0 ] || LADDERS=(drmcore i915 amdgpu)
cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
[ -z "${LINUXKPI_TARBALL:-}" ] && [ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
field() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); v=d[sys.argv[2]]; print(len(v) if isinstance(v,list) else v)' "$1" "$2"; }
limit() { sed -n "s/^$2=//p" "compat/linuxkpi/units/$1.ratchet"; }

# Renoir bring-up work list (Lenovo 21DL): undefined symbols per cumulative stage probe/smu/dcn21 may only fall.
renoir_stages() {
    local args=(--stages tools/lkpidrm/renoir-stages.tsv --ratchet compat/linuxkpi/units/amdgpu.ratchet)
    python3 -I tools/lkpidrm/undefgroups.py "$1" "${args[@]}" > "$D/stages.txt" 2>&1 \
        && ok "amdgpu renoir stages: $(tr '\n' ' ' < "$D/stages.txt")" || { bad "amdgpu renoir stage ratchet"; cat "$D/stages.txt"; }
    python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["undefined_by"]["lkpidrm_counter_proof"]=[sys.argv[3]]; json.dump(d,open(sys.argv[2],"w"))' \
        "$1" "$D/stages-mutant.json" drivers/gpu/drm/amd/amdgpu/amdgpu_device.c
    python3 -I tools/lkpidrm/undefgroups.py "$D/stages-mutant.json" "${args[@]}" > /dev/null 2>&1 \
        && bad "counter-proof: a new undefined symbol in amdgpu_device.c passes the renoir probe stage" \
        || ok "counter-proof: a new undefined symbol in amdgpu_device.c trips the renoir probe stage"
}
tree=$(bash compat/linuxkpi/fetch.sh drmtree "$D/f" 2>"$D/f.err")
[ -n "$tree" ] && [ -f "$tree/drivers/gpu/drm/drm_mm.c" ] && ok "fetch: drmtree from the pinned tarball, tree sha256 verified" || { bad "fetch drmtree"; cat "$D/f.err"; }
sed 's/7121a0b344e8ae4279371979b80934ad4f07b802a0d6b99e097a8f5042badae8/0000000000000000000000000000000000000000000000000000000000000000/' compat/linuxkpi/sources.tsv > "$D/bad.tsv"
LKPI_SOURCES="$D/bad.tsv" bash compat/linuxkpi/fetch.sh drmtree "$D/f-bad" >/dev/null 2>&1; [ $? -eq 3 ] && ok "counter-proof: wrong tree hash rejected (DRM code is never patched)" || bad "counter-proof: wrong tree hash accepted"
# The pinned lists are exactly what mkunits.py derives from the tree: the whole driver (every chip generation) minus the
# justified rows of units/exceptions.txt, so a list can neither shrink nor drift unnoticed.
mkdir -p "$D/regen" && cp compat/linuxkpi/units/exceptions.txt "$D/regen/" && python3 -I tools/lkpidrm/mkunits.py "$tree" "$D/regen" > /dev/null
for ladder in "${LADDERS[@]}"; do
    cmp -s "compat/linuxkpi/units/$ladder.txt" "$D/regen/$ladder.txt" && ok "$ladder: unit list = the whole driver minus units/exceptions.txt" || bad "$ladder: unit list differs from the derived one (run tools/lkpidrm/mkunits.py)"
done
cmp -s compat/linuxkpi/units/amdgpu.fpu "$D/regen/amdgpu.fpu" && ok "amdgpu: FPU units = the Kbuild CC_FLAGS_FPU rules" || bad "amdgpu.fpu differs from the derived one (run tools/lkpidrm/mkunits.py)"
# SSE registers belong to the interrupted process everywhere outside the CC_FLAGS_FPU units.
( . compat/linuxkpi/flags.sh; lkpi_flags compat/linuxkpi/shim; lkpi_driver_flags amdgpu
  lkpi_unit_cflags drivers/gpu/drm/amd/amdgpu/amdgpu_device.c; [[ " ${LKPI_UNIT_CFLAGS[*]} " == *" -mgeneral-regs-only "* ]] || exit 1
  lkpi_unit_cflags "$(head -1 "$LKPI_FPU_UNITS")"; [[ " ${LKPI_UNIT_CFLAGS[*]} " != *" -mgeneral-regs-only "* ]] ) \
    && ok "amdgpu: only the FPU units are compiled with SSE" || bad "amdgpu: SSE is on outside the FPU units (or off inside)"
[ "$(ls compat/linuxkpi/units/*.libs)" = compat/linuxkpi/units/drmbase.libs ] && ok "one library list for the DRM base module" || bad "a per-driver library list is back: $(ls compat/linuxkpi/units/*.libs | tr '\n' ' ')"
sed 1d "compat/linuxkpi/units/${LADDERS[0]}.txt" | cmp -s - "$D/regen/${LADDERS[0]}.txt" && bad "counter-proof: a list with a dropped unit equals the derived one" || ok "counter-proof: a list with one unit dropped is detected"
[ "$(git ls-files 'drivers/*' 'lib/*.c' | wc -l)" -eq 0 ] && ok "repo tracks no Linux driver or library file" || bad "repo tracks Linux source files"

for ladder in "${LADDERS[@]}"; do
    lists=("compat/linuxkpi/units/$ladder.txt")
    [ "$ladder" = drmcore ] || lists+=(compat/linuxkpi/units/drmbase.libs)
    units=$(cat "${lists[@]}" | sort -u | grep -c .)
    if ! LKPI_TREE="$tree" bash compat/linuxkpi/treeprobe.sh "$ladder" "$D/$ladder.json" > "$D/$ladder.txt" 2>&1; then
        bad "$ladder: probe run"; tail -5 "$D/$ladder.txt"; continue
    fi
    ok "$ladder: $(tail -1 "$D/$ladder.txt")"
    cp "$D/$ladder.json" "${LKPIDRM_KEEP:-$D}/$ladder.json" 2>/dev/null
    [ -z "${LKPIDRM_MEASURE:-}" ] || continue
    u=$(field "$D/$ladder.json" units_ok); h=$(field "$D/$ladder.json" headers_missing); n=$(field "$D/$ladder.json" undefined)
    [ "$(field "$D/$ladder.json" units)" -eq "$units" ] && ok "$ladder: probe covered all $units pinned units" || bad "$ladder: probe covered a different unit count"
    [ "$u" -ge "$(limit $ladder units_ok_min)" ] && ok "$ladder ratchet: units compiling $u >= $(limit $ladder units_ok_min)" || bad "$ladder ratchet: units compiling $u < $(limit $ladder units_ok_min)"
    [ "$h" -le "$(limit $ladder headers_missing_max)" ] && ok "$ladder ratchet: headers missing $h <= $(limit $ladder headers_missing_max)" || bad "$ladder ratchet: headers missing $h > $(limit $ladder headers_missing_max)"
    [ "$n" -le "$(limit $ladder undefined_max)" ] && ok "$ladder ratchet: undefined symbols of compiling units $n <= $(limit $ladder undefined_max)" || bad "$ladder ratchet: undefined symbols $n > $(limit $ladder undefined_max)"
    [ "$ladder" = amdgpu ] && renoir_stages "$D/$ladder.json"
done

# Subsystems Osum does not have are listed in the kconfig_drm.h comment and must stay unset: defining one again brings
# back its undefined symbols (and the Kbuild-guarded units that cannot compile without it). The list is the comment itself.
KCONFIG=compat/linuxkpi/shim/include/osum/kconfig_drm.h
config_off_names() { sed -n 's/^ \*   \(CONFIG_[A-Z0-9_]*\) .*/\1/p' "$1"; }
config_off_set() { local n; for n in $(config_off_names "$1"); do grep -q "^#define $n " "$1" && echo "$n"; done; }
off_count=$(config_off_names "$KCONFIG" | wc -l)
[ "$off_count" -ge 1 ] && [ -z "$(config_off_set "$KCONFIG")" ] && ok "kconfig: $off_count absent subsystems stay unset" || bad "kconfig: an absent subsystem is set again: $(config_off_set "$KCONFIG")"
{ cat "$KCONFIG"; echo "#define $(config_off_names "$KCONFIG" | head -1) 1"; } > "$D/kconfig-mutant.h"
[ -n "$(config_off_set "$D/kconfig-mutant.h")" ] && ok "counter-proof: a re-enabled subsystem is detected" || bad "counter-proof: re-enabled subsystem not detected"

# A shim without a basic header must make the first ladder worse, otherwise the ratchet is blind.
if [ -z "${LKPIDRM_MEASURE:-}" ]; then
    first=${LADDERS[0]}
    cp -r compat/linuxkpi/shim "$D/shim-minus"; rm "$D/shim-minus/include/linux/list.h"
    if LKPI_SHIM="$D/shim-minus" LKPI_TREE="$tree" bash compat/linuxkpi/treeprobe.sh "$first" "$D/m.json" > "$D/m.txt" 2>&1; then
        hm=$(field "$D/m.json" headers_missing)
        [ "$hm" -gt "$(limit $first headers_missing_max)" ] && ok "counter-proof: shim without linux/list.h trips the $first ratchet ($hm missing)" || bad "counter-proof: ratchet blind to a removed header ($hm)"
    else
        ok "counter-proof: shim without linux/list.h fails the probe build"
    fi
fi
summary_emit "$pass" "$fail"
