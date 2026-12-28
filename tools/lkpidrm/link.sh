#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpidrmlink [i915|amdgpu] (default i915): the whole module set of one driver (base module: shim runtime, Linux DRM core, libraries; driver module: every unit of
# the ladder and its entry) links on the host. The ladder only compares symbol names per unit; the linker also sees what the shim objects
# themselves need, two definitions of one name, and an init function nobody calls.
# `link.sh amdgpu` stays red until the amdgpu ladder reaches 0 undefined (r1707); the gate run is the i915 one.
# Env: LKPI_LINK_KEEP=<dir> keeps the objects and the linked files.
set -uo pipefail
cd "$(dirname "$0")/../.."
DRIVER=${1:-i915}
. tools/lib/summary.sh; summary_begin LKPIDRMLINK
. tools/lib/tmpdir.sh
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fin() { [ -z "${LKPI_LINK_KEEP:-}" ] || { mkdir -p "$LKPI_LINK_KEEP" && cp -r "$D/obj" "$D"/*.elf "$LKPI_LINK_KEEP/"; }; summary_emit "$pass" "$fail" 12; exit $?; }
SHIM=compat/linuxkpi/shim
OBJ=$D/obj

tree=$(lkpi_drm_tree "$D" 2> "$D/f.err")
[ -n "$tree" ] && ok "fetch: drmtree, tree sha256 verified" || { bad "fetch drmtree"; cat "$D/f.err"; fin; }

LKPI_TREE="$tree" LKPI_KEEP_OBJS="$OBJ" bash compat/linuxkpi/treeprobe.sh "$DRIVER" "$D/probe.json" > "$D/probe.txt" 2>&1 \
    && grep -q 'complete=True' "$D/probe.txt" && ok "objects: $(tail -1 "$D/probe.txt")" || { bad "objects"; tail -5 "$D/probe.txt"; fin; }
units=$(cat "compat/linuxkpi/units/$DRIVER.txt" compat/linuxkpi/units/drmbase.libs | sort -u | grep -c .)
[ "$(ls "$OBJ/units" | wc -l)" -eq "$units" ] && ok "every pinned unit has an object ($units)" || bad "$(ls "$OBJ/units" | wc -l) objects for $units units"

lkpi_flags "$SHIM"
lkpi_drm_setup "$DRIVER" "$SHIM" "$tree" "$D/stage"
{ lkpi_cc_drvmain "$OBJ/shim/drvmain.o" "$DRIVER" && lkpi_cc_driver_hooks "$OBJ/shim/hooks.o" "$DRIVER"; } 2> "$D/cc.txt" \
    && ok "module entry compiles" || { bad "module entry"; head -5 "$D/cc.txt"; fin; }

# Base and driver are two modules in the kernel, each with its own entry; in one image the base's needs another name.
objcopy --redefine-sym module_init=base_module_init --redefine-sym module_exit=base_module_exit "$OBJ/shim/rt_drm_main.o"

# The module ABI is the only thing the set may leave open; every k_* name gets an address so the final link has to resolve the rest.
KERNEL_SYMS=$(sed -n '/#define OSUM_KERNEL_SYMBOLS/,/[^\\]$/p' "$SHIM/include/osum/osum_if.h" | grep -o '\bk_[a-z0-9_]*')
abi_args=(); for s in $KERNEL_SYMS; do abi_args+=("--defsym=$s=0x1000"); done

# link <out> <object...>: a final link, which fails on an undefined and on a doubly defined symbol.
link() { ld -static -nostdlib -e module_init "${abi_args[@]}" -o "$1" "${@:2}" 2> "$1.txt"; }
symbols_of() { grep -oE "(undefined reference to|multiple definition of) .[A-Za-z0-9_.]+" "$1" | sort -u; }

if link "$D/drv.elf" "$OBJ"/shim/*.o "$OBJ"/units/*.o; then ok "link: 0 undefined, 0 duplicate symbols ($(ls "$OBJ"/*/*.o | wc -l) objects)"; else
    bad "link: $(symbols_of "$D/drv.elf.txt" | grep -c undefined) undefined, $(symbols_of "$D/drv.elf.txt" | grep -c multiple) duplicate"; symbols_of "$D/drv.elf.txt" | head -20; fin
fi
[ -z "$(nm -u "$D/drv.elf")" ] && ok "no weak reference is left open either" || { bad "open weak references"; nm -u "$D/drv.elf" | head; }
printf '        %s\n' "$(size "$D/drv.elf" | awk 'NR==2 { print "text " $1 " data " $2 " bss " $3 }')"

# inits <shim object dir>: the Linux init functions of the set that neither module entry calls.
inits() { comm -23 <(nm --defined-only -A "$OBJ"/units/*.o "$1"/unit_*.o | grep -o 'lkpi_init_.*' | sort -u) <(nm -u "$1/rt_drm_main.o" "$1/drvmain.o" | grep -o 'lkpi_init_.*' | sort -u); }
[ -z "$(inits "$OBJ/shim")" ] && ok "the module entries run every initcall of the linked modules" || bad "initcalls nobody runs: $(inits "$OBJ/shim" | tr '\n' ' ')"

# own_structs <shim dir>: DRM structures or drm/ headers of our own. Drivers and shim must share Linux's one layout (GPU plan 3.2).
own_structs() { grep -rnE '^(struct|union|enum) drm_[a-z_]+ \{' "$1"; find "$1/include/drm" -type f 2> /dev/null; }
[ -z "$(own_structs "$SHIM")" ] && ok "the shim defines no DRM structure of its own" || bad "parallel DRM structures: $(own_structs "$SHIM" | head -3 | tr '\n' ' ')"

# Counter-proofs on copies of the object list.
lkpi_drm_setup "$DRIVER" "$SHIM" "$tree" "$D/stage"
lkpi_drm_mutant "$D/m0" "$OBJ/shim" drmrt/drm_main.c '/"drm_mipi_dsi", /d' > "$D/m0.txt" 2>&1 || bad "counter-proof: the entry without the initcall does not compile"
[ "$(inits "$D/m0/objs")" = lkpi_init_mipi_dsi_bus_init ] && ok "counter-proof: a dropped initcall is named" || bad "counter-proof: dropped initcall not seen"
printf 'struct drm_device {\n\tint minor;\n};\n' >> "$D/m0/shim/include/linux/module.h"
[ -n "$(own_structs "$D/m0/shim")" ] && ok "counter-proof: a drm_device in the shim is named" || bad "counter-proof: own drm_device not seen"
others=(); for o in "$OBJ"/shim/*.o "$OBJ"/units/*.o; do [ "$(basename "$o")" = rt_dmabuf.o ] || others+=("$o"); done
link "$D/m1.elf" "${others[@]}" && bad "counter-proof: the link passes without the dma-buf runtime" || {
    symbols_of "$D/m1.elf.txt" | grep -q 'undefined.*dma_buf_export' && ok "counter-proof: a missing runtime unit is undefined ($(symbols_of "$D/m1.elf.txt" | grep -c undefined) symbols)" || bad "counter-proof: wrong failure"; }
printf 'int drm_gem_object_init(void); int drm_gem_object_init(void) { return 0; }\n' > "$D/second.c" && "$LKPI_CC" -ffreestanding -c "$D/second.c" -o "$D/second.o"
link "$D/m2.elf" "$OBJ"/shim/*.o "$OBJ"/units/*.o "$D/second.o" && bad "counter-proof: a second drm_gem_object_init links" || {
    symbols_of "$D/m2.elf.txt" | grep -q 'multiple definition.*drm_gem_object_init' && ok "counter-proof: a parallel copy of a DRM core function is a duplicate" || bad "counter-proof: wrong failure"; }
fin
