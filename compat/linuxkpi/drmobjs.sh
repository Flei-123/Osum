# SPDX-License-Identifier: GPL-2.0-only
# Compiles the parts of a DRM module set into object files: the shim base (src/), the DRM runtime (drmrt/) and unmodified Linux
# units. Source after flags.sh. One compile per call site would drift apart, so the ladders, the link gate, the drmlib host test
# and the module builds (bochs, gcbridge) all use these functions.

# lkpi_drm_setup <ladder> <shim> <tree> <stage-dir>: flags for the calls below; fetches the shared generated headers once.
lkpi_drm_setup() {
	LKPI_SET_SHIM=$2; LKPI_SET_TREE=$3
	mkdir -p "$4"
	lkpi_fetch_headers "$1" "$4/hdr"
	lkpi_flags "$2"
	lkpi_driver_flags "$1"
	[ -d "$4/first" ] || lkpi_stage_drm_headers "$3" "$4"
	lkpi_tree_flags "$1" "$3" "$4"
}

lkpi_cc_base() { "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$LKPI_SET_SHIM/src/$1.c" -o "$2"; }
lkpi_cc_rt() { "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRM_RT_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -c "$LKPI_SET_SHIM/drmrt/$1.c" -o "$2"; }
# Drivers of our own that are written against the real DRM headers (gembridge/qemu); <name> is a path in the repository without .c.
lkpi_cc_own() { "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRM_RT_FLAGS[@]}" -DLKPI_MULTI_INIT ${LKPI_OWN_DEFS:-} "${LKPI_TREE_FLAGS[@]}" -c "$1.c" -o "$2"; }
# lkpi_cc_unit <unit> <out.o> [source]: <source> is a changed copy of the unit (mutants); it sees the same headers.
lkpi_cc_unit() {
	lkpi_unit_cflags "$1"
	"$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_UNIT_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -I"$LKPI_INC" \
		-I"$LKPI_SET_TREE/$(dirname "$1")" -I"$LKPI_SET_TREE/lib" -I"$LKPI_SET_TREE" -c "${3:-$LKPI_SET_TREE/$1}" -o "$2"
}

# lkpi_objs <kind: base|rt|own|unit> <object-dir> <name...>: compiles in parallel (LKPI_JOBS); fails when one compile fails.
lkpi_objs() {
	local kind=$1 dir=$2 name failed
	shift 2
	mkdir -p "$dir"
	failed=$(mktemp)
	for name in "$@"; do
		# The result goes through a file: "wait -n" reports 127 for a job that ended before it was waited for.
		{ "lkpi_cc_$kind" "$name" "$dir/${kind}_${name//\//_}.o" || echo "$name" >> "$failed"; } &
		while [ "$(jobs -rp | wc -l)" -ge "${LKPI_JOBS:-4}" ]; do wait -n || true; done
	done
	wait
	if [ -s "$failed" ]; then echo "does not compile: $(tr '\n' ' ' < "$failed")" >&2; rm -f "$failed"; return 1; fi
	rm -f "$failed"
}

# lkpi_drm_runtime_objs <object-dir>: everything a DRM module set needs from us plus the Linux DRM core.
lkpi_drm_runtime_objs() {
	lkpi_objs base "$1" $LKPI_DRM_BASE_SOURCES && lkpi_objs rt "$1" $LKPI_DRM_RT_UNITS && lkpi_objs unit "$1" $LKPI_DRM_RT_TREE_UNITS
}

# lkpi_cc_drvmain <out.o> <entry>: module entry of a driver whose module_init()/module_exit() functions are <entry>_init/_exit.
lkpi_cc_drvmain() {
	local defs=()
	[ -z "${LKPI_TEST_PCI_ID:-}" ] || defs=("-DLKPI_TEST_PCI_ID=$LKPI_TEST_PCI_ID")
	[ ! -f "$LKPI_SET_SHIM/driver/$2_hooks.c" ] || defs+=(-DLKPI_DRIVER_HOOKS)
	local fw=()
	[ -z "${LKPI_FW_INC:-}" ] || fw=(-DLKPI_FIRMWARE_PINS "-I$LKPI_FW_INC")
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${defs[@]}" "${fw[@]}" "-DLKPI_DRIVER_INIT=lkpi_init_$2_init" "-DLKPI_DRIVER_EXIT=lkpi_exit_$2_exit" \
		-c "$LKPI_SET_SHIM/driver/drvmain.c" -o "$1"
}

# lkpi_cc_driver_hooks <out.o> <entry>: the hooks of a driver that has some (shim/driver/<entry>_hooks.c, seen by
# lkpi_cc_drvmain too). It is compiled with the flags and headers of the driver's own units.
lkpi_cc_driver_hooks() {
	local source=$LKPI_SET_SHIM/driver/$2_hooks.c
	[ ! -f "$source" ] || lkpi_cc_unit "drivers/gpu/drm/$2/$2_hooks.c" "$1" "$source"
}

# lkpi_drm_base_objs <object-dir>: the base module "linuxkpi" every DRM driver module requires. One library list for all
# drivers: a list per driver would only make the drivers' base modules differ.
lkpi_drm_base_objs() {
	local libs
	mapfile -t libs < <(grep . compat/linuxkpi/units/drmbase.libs)
	lkpi_drm_runtime_objs "$1" && lkpi_objs unit "$1" "${libs[@]}"
}

# lkpi_drm_link_base <object-dir> <linuxkpi.o>
lkpi_drm_link_base() { ld -r -o "$2" "$1"/*.o; }

# lkpi_drm_mutant <out> <object-dir> <file below shim/> <sed expression>: <out>/objs is a copy of the object set in which that one
# file of the shim is changed and compiled again. Fails when the expression changes nothing (the gate is stale).
lkpi_drm_mutant() {
	local out=$1 shim=$LKPI_SET_SHIM kind=base
	case "$3" in drmrt/*) kind=rt ;; esac
	rm -rf "$out"; mkdir -p "$out"; cp -r "$shim" "$out/shim"; cp -r "$2" "$out/objs"
	sed -i "$4" "$out/shim/$3"
	if cmp -s "$shim/$3" "$out/shim/$3"; then echo "mutant of $3 did not apply" >&2; return 1; fi
	LKPI_SET_SHIM=$out/shim lkpi_objs "$kind" "$out/objs" "$(basename "$3" .c)"
}

# lkpi_link_harness <linuxkpi.o> <driver.o> <binary>: the two modules on the host kernel stand-in (hosttest/harness.c).
lkpi_link_harness() {
	local inc=$LKPI_SET_SHIM/include
	objcopy --redefine-sym module_init=shim_module_init --redefine-sym module_exit=shim_module_exit \
		--redefine-sym lkpi_kms_client_attach=shim_kms_client_attach "$1" "$3.kpi.o"
	objcopy --redefine-sym module_init=driver_module_init --redefine-sym module_exit=driver_module_exit "$2" "$3.drv.o"
	"$LKPI_CC" -O1 -ffreestanding -fno-builtin -nostdlib -static -no-pie -fno-pic -fno-stack-protector -Wall -Wextra -Werror "-I$inc" \
		compat/linuxkpi/hosttest/harness.c compat/linuxkpi/hosttest/fake_gc.c compat/linuxkpi/hosttest/fake_frames.c \
		compat/linuxkpi/hosttest/fake_ports.c compat/linuxkpi/hosttest/fake_intel.c compat/linuxkpi/hosttest/fake_opregion.c compat/linuxkpi/hosttest/fake_fwstore.c \
		compat/linuxkpi/hosttest/format_report.c compat/linuxkpi/hosttest/fake_files.c compat/linuxkpi/hosttest/gem_paths.c compat/linuxkpi/hosttest/gem_leak.c \
		"$3.kpi.o" "$3.drv.o" -o "$3"
}

# lkpi_drm_tree <work-dir>: prints the path of the verified pinned tree (LKPI_TREE: one the caller already has).
lkpi_drm_tree() {
	local cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
	if [ -n "${LKPI_TREE:-}" ]; then echo "$LKPI_TREE"; return; fi
	[ -z "${LINUXKPI_TARBALL:-}" ] && [ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
	bash compat/linuxkpi/fetch.sh drmtree "$1/fetch"
}
