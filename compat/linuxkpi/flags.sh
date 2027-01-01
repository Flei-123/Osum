# SPDX-License-Identifier: GPL-2.0-only
# Shared base runtime both module sets link: polled IRQ slots, DMA mapping + pages, PCI function access (config space,
# capabilities, BAR iomap, IRQ vectors, power state, link capabilities), jiffies clock, timers, work items, the flows they
# run on and the sleeping locks, scatterlists,
# object caches and kv*/vmalloc on the heap, the device model (names, drvdata, devres), firmware loading and the no-op
# sysfs/debugfs/seq_file surface.
LKPI_FLOW_SOURCES="flow flow_switch lock"
LKPI_COMMON_SOURCES="irq dma_mem page_map pci_dev pci_platform pci_power pci_link time sched workqueue $LKPI_FLOW_SOURCES task waitq hrtimer tasklet random sg slab kmem_cache kvmem device sysfs firmware"
LKPI_WIFI_SOURCES="wifi_skb dma_mem page_map wifi_txq wifi_hw wifi_dispatch wifi_restart wifi_upcall wifi_diag wifi_apcaps"
LKPI_WIFI_MODULE_SOURCES="heap heap_blocks heap_pages string printk printk_pointer bitops pci wifi_skb wifi_dev wifi_cfg wifi_mac wifi_lib $LKPI_COMMON_SOURCES wifi_net wifi_txq wifi_frames wifi_chanctx wifi_hw wifi_dispatch wifi_restart wifi_upcall wifi_diag wifi_apcaps wifi_glue shim_main wifi_main"
# What a DRM module set links besides drmrt and the Linux DRM core: module entry, heap, PCI, the GEM bridge, the shared base runtime.
LKPI_DRM_BASE_SOURCES="heap heap_blocks heap_pages string printk printk_pointer resource memtype pci shim_main drm_gem_bridge drm_gc_kernel bitops $LKPI_COMMON_SOURCES"
LKPI_WIFI_RT_SOURCES="bitops wifi_skb dma_mem page_map slab kmem_cache kvmem time random sched workqueue $LKPI_FLOW_SOURCES task waitq hrtimer tasklet wifi_net sg wifi_dev device sysfs firmware irq wifi_diag"
LKPI_HEAP_TEST_SOURCES="heap heap_blocks heap_pages kmem_cache string"
LKPI_WIFI_DRIVER_SOURCES="wifi_fake wifi_drvmain"
# Shim units of the rtw89 package that include the driver's own headers (state dump, pre-scan channel, debug sink);
# built like driver units against the pinned tree.
LKPI_RTW89_SHIM_UNITS="rtw_diag rtw_scan rtw_debug"
# DRM runtime (shim/drmrt): generic kernel functions of the DRM libraries and drivers. Built like driver units because they include
# real DRM-family headers (ww_mutex.h), but with warnings on: it is our code. kv*/kmemdup come from the shared runtime
# (src/kvmem.c, LKPI_DRMLIB_BASE), which the drmlib host tests compile next to these units.
LKPI_DRM_RT_UNITS="ww_mutex rcu bitmap irq_work xarray_rt cpuhp gem notifier strlib uaccess i2c workers sscanf int128 arch_x86 intel_stolen intel_frontbuffer pci_extra acpi_rt devmodel files mm_pages shmem vmap dmabuf dmabuf_file pseudo_fs kms_buffer kms_client kms_heads kms_mirror kms_card kms_cursor drm_main user_call map_capture file_ops shm_export"
# The part of the base the host test drmlib links; what else a base source provides is played by the test (slab, scheduler).
LKPI_DRMLIB_BASE="kvmem memtype dma_mem page_map sg lock"
# Linux library units that are part of the runtime (unmodified, built like the shim units, counted as provided for the ladders).
LKPI_DRM_RT_TREE_UNITS="lib/radix-tree.c lib/bitrev.c lib/ratelimit.c"
# The Linux DRM core itself (device, file, ioctl dispatch, GEM, PRIME, mode objects, vblank, syncobj ...), also unmodified: drivers see the
# real drm_device/drm_file/drm_gem_object, there is no second set of these structures in the shim.
LKPI_DRM_CORE_NAMES="drv file ioctl auth lease gem prime syncobj vblank mode_config mode_object client client_modeset sysfs pci"
for _name in $LKPI_DRM_CORE_NAMES; do LKPI_DRM_RT_TREE_UNITS+=" drivers/gpu/drm/drm_$_name.c"; done
unset _name
# The bochs driver and the helper libraries only it selects.
LKPI_BOCHS_UNITS="drivers/gpu/drm/tiny/bochs.c drivers/gpu/drm/drm_gem_vram_helper.c drivers/gpu/drm/drm_simple_kms_helper.c"
# The fake GPU driver of the gate gcbridge (our own source, no .c suffix here).
LKPI_FAKEGC_SOURCES="compat/linuxkpi/gembridge/qemu/fakegc compat/linuxkpi/gembridge/qemu/engine compat/linuxkpi/gembridge/qemu/drmcheck compat/linuxkpi/gembridge/qemu/vblankcheck"
LKPI_DRM_RT_FLAGS=(-D__KERNEL__ -DKBUILD_MODNAME=\"drmrt\" -include osum/kconfig_drm.h)
LKPI_CC="${CC:-gcc-12}"
command -v "$LKPI_CC" >/dev/null 2>&1 || LKPI_CC=gcc

lkpi_flags() {
	# The -fno-strict-*/null-pointer trio is what Linux itself is built with: its code relies on type punning, wrapping and
	# checks on computed pointers that the C standard would let the compiler remove.
	LKPI_CFLAGS=(-O2 -fno-strict-aliasing -fno-strict-overflow -fno-delete-null-pointer-checks -ffreestanding -nostdinc -fno-pic -mcmodel=small -mno-red-zone -mgeneral-regs-only
		-fno-stack-protector -fno-asynchronous-unwind-tables -fno-common -fcf-protection=none
		-fno-tree-loop-distribute-patterns -Wall -Wextra -Werror -Wno-unused-parameter "-I$1/include")
	[ -z "${LKPI_INC:-}" ] || LKPI_CFLAGS+=(-isystem "$LKPI_INC")
}

# Row of sources.tsv that holds the tree a ladder is measured against (the three DRM ladders share one pinned tree).
lkpi_source_row() {
	case "$1" in
		drmcore|i915|amdgpu|bochs|fakegc) echo drmtree ;;
		*) echo "$1" ;;
	esac
}

# Include directories the amdgpu Kbuild files add (amd/amdgpu, amd/pm, amd/display Makefiles); the display code names headers
# relative to these, so a missing one shows up as a "missing header" that is really a missing -I.
LKPI_AMDGPU_INCLUDE_DIRS="amd/include amd/include/asic_reg amd/amdgpu amd/pm/inc amd/acp/include amd/amdkfd
	amd/pm/swsmu amd/pm/swsmu/inc amd/pm/swsmu/inc/pmfw_if amd/pm/swsmu/smu11 amd/pm/swsmu/smu12 amd/pm/swsmu/smu13
	amd/pm/swsmu/smu14 amd/pm/powerplay/inc amd/pm/powerplay/smumgr amd/pm/powerplay/hwmgr amd/pm/legacy-dpm
	amd/display amd/display/include amd/display/amdgpu_dm amd/display/dc amd/display/dc/dml amd/display/dc/inc
	amd/display/dc/inc/hw amd/display/dc/clk_mgr amd/display/dc/hwss amd/display/dc/resource amd/display/dc/dsc
	amd/display/dc/optc amd/display/dc/dpp amd/display/dc/hubbub amd/display/dc/dccg amd/display/dc/hubp
	amd/display/dc/dio amd/display/dc/dwb amd/display/dc/hpo amd/display/dc/mmhubbub amd/display/dc/mpc
	amd/display/dc/opp amd/display/dc/pg amd/display/modules/inc amd/display/modules/freesync amd/display/modules/color
	amd/display/modules/info_packet amd/display/modules/power amd/display/modules/hdcp amd/display/dmub/inc
	amd/display/dc/clk_mgr/dce100 amd/display/dc/dml2 amd/display/dc/dml2/dml21 amd/display/dc/dml2/dml21/inc amd/display/dc/dml2/dml21/src/inc
	amd/display/dc/dml2/dml21/src/dml2_core amd/display/dc/dml2/dml21/src/dml2_dpmm amd/display/dc/dml2/dml21/src/dml2_mcg
	amd/display/dc/dml2/dml21/src/dml2_pmo amd/display/dc/dml2/dml21/src/dml2_standalone_libraries"

# DRM ladders: the pinned tree supplies only the DRM-family headers (units/drm-hdr.txt). "first" entries are searched before
# the shim (it has no drm/ headers of its own), "last" entries are user-ABI headers after the shim. Every other generic kernel header must come from the shim, so a gap there is a real gap of the shim.
lkpi_stage_drm_headers() {
	local tree=$1 dest=$2 pos src dst
	mkdir -p "$dest/first" "$dest/last"
	while read -r pos src; do
		case "$src" in include/uapi/*) dst=${src#include/uapi/} ;; arch/x86/include/*) dst=${src#arch/x86/include/} ;; *) dst=${src#include/} ;; esac
		if [ -d "$tree/$src" ]; then
			mkdir -p "$dest/$pos/$dst" && cp -r "$tree/$src". "$dest/$pos/$dst/"
		else
			mkdir -p "$dest/$pos/$(dirname "$dst")" && cp "$tree/$src" "$dest/$pos/$dst"
		fi
	done < compat/linuxkpi/units/drm-hdr.txt
	# Real DRM headers include their user ABI as <uapi/drm/drm.h>.
	ln -s "$tree/include/uapi" "$dest/last/uapi"
}

# LKPI_PRE_FLAGS go before the shim include, LKPI_TREE_FLAGS after it; both are empty for the other drivers.
lkpi_tree_flags() {
	local ladder=$1 tree=$2 stage=$3 d
	LKPI_PRE_FLAGS=(); LKPI_TREE_FLAGS=()
	case "$ladder" in
		drmcore|i915|amdgpu|bochs|fakegc) LKPI_PRE_FLAGS=("-I$stage/first"); LKPI_TREE_FLAGS=(-isystem "$stage/last") ;;
	esac
	case "$ladder" in
		i915) LKPI_TREE_FLAGS+=("-I$tree/drivers/gpu/drm/i915") ;;
		amdgpu) for d in $LKPI_AMDGPU_INCLUDE_DIRS; do
				LKPI_TREE_FLAGS+=("-I$tree/drivers/gpu/drm/$d")
			done ;;
	esac
}

# The units Kbuild builds with CC_FLAGS_FPU (derived by tools/lkpidrm/mkunits.py). Only they may use SSE registers: they run
# between DC_FP_START and DC_FP_END, anywhere else those registers belong to the interrupted process.
LKPI_FPU_UNITS=compat/linuxkpi/units/amdgpu.fpu

# lkpi_unit_cflags <unit>: fills LKPI_UNIT_CFLAGS with LKPI_CFLAGS as that unit needs them.
lkpi_unit_cflags() {
	local f
	LKPI_UNIT_CFLAGS=("${LKPI_CFLAGS[@]}")
	grep -qxF "$1" "$LKPI_FPU_UNITS" || return 0
	LKPI_UNIT_CFLAGS=()
	for f in "${LKPI_CFLAGS[@]}"; do [ "$f" = -mgeneral-regs-only ] || LKPI_UNIT_CFLAGS+=("$f"); done
}

lkpi_driver_headers() {
	LKPI_DRIVER_HEADERS=""
	case "$1" in
		iwlwifi|rtw89|wifi) LKPI_DRIVER_HEADERS="hdr-wifi" ;;
	esac
}

lkpi_fetch_headers() {
	local set=$1 work=$2 hdr path
	[ -z "${LKPI_INC:-}" ] || return 0
	if [ -z "${LINUXKPI_TARBALL:-}" ]; then
		local cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
		[ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
	fi
	lkpi_driver_headers "$set"
	mkdir -p "$work/inc/linux"
	for hdr in $LKPI_DRIVER_HEADERS; do
		path=$(bash compat/linuxkpi/fetch.sh "$hdr" "$work/$hdr") || return 1
		cp -r "$path/include/net" "$work/inc/"
		cp "$path"/include/linux/*.h "$path"/include/uapi/linux/*.h "$work/inc/linux/"
	done
	LKPI_INC="$work/inc"
}

# Warnings of unmodified Linux code are its own business, but three of them mean a gap in the shim: a function without a
# prototype returns int, which cuts every returned pointer to 32 bits, and an unknown macro at file scope (an initcall, say)
# silently does nothing. amdgpu still has such gaps in units nothing links yet.
lkpi_drm_unit_warnings() {
	LKPI_DRM_UNIT_WARNINGS=(-Wno-error -Wno-all -Wno-extra -Werror=implicit-function-declaration -Werror=implicit-int -Werror=int-conversion)
	[ "$1" != amdgpu ] || LKPI_DRM_UNIT_WARNINGS=(-Wno-error -w)
}

lkpi_driver_flags() {
	LKPI_DRIVER_FLAGS=()
	lkpi_drm_unit_warnings "$1"
	case "$1" in
		iwlwifi) LKPI_DRIVER_FLAGS=(-Wno-error -w -D__KERNEL__ -DKBUILD_MODNAME='"iwlwifi"' -DLKPI_MULTI_INIT -include osum/kconfig_iwlwifi.h) ;;
		rtw89) LKPI_DRIVER_FLAGS=(-Wno-error -w -D__KERNEL__ -DKBUILD_MODNAME='"rtw89"' -DLKPI_MULTI_INIT -include osum/kconfig_rtw89.h) ;;
		drmcore|i915|amdgpu|bochs|fakegc) LKPI_DRIVER_FLAGS=("${LKPI_DRM_UNIT_WARNINGS[@]}" -D__KERNEL__ "-DKBUILD_MODNAME=\"$1\"" "-DKBUILD_BASENAME=\"$1\"" -DLKPI_MULTI_INIT -include osum/kconfig_drm.h)
			# The i915 Makefile sets -DI915 for the whole tree: headers shared with xe keep their prototypes only then.
			[ "$1" != i915 ] || LKPI_DRIVER_FLAGS+=(-DI915) ;;
	esac
}
