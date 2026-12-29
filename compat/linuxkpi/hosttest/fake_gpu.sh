# SPDX-License-Identifier: GPL-2.0-only
# Test double of a GPU that finishes every request at once, for client lifetime tests on the host: there is no hardware
# behind the fake registers, so no request would ever complete and nothing a draw holds could be freed. A few i915 units are
# recompiled from patched copies; the driver a package ships is never touched.
# Needs compat/linuxkpi/flags.sh, drmobjs.sh and a finished lkpi_drm_setup.

# lkpi_fake_gpu_unit <tree> <work-dir> <driver-obj-dir> <unit below i915/> <sed expression>: fails when the patch no longer applies.
lkpi_fake_gpu_unit() {
	local rel=drivers/gpu/drm/i915/$4 copy obj
	copy=$2/$(basename "$4")
	obj=$3/unit_$(echo "$rel" | tr / _).o
	sed "$5" "$1/$rel" > "$copy"
	if cmp -s "$copy" "$1/$rel"; then echo "fake gpu: patch of $4 did not apply" >&2; return 1; fi
	[ -f "$obj" ] || { echo "fake gpu: $obj is not part of the driver" >&2; return 1; }
	lkpi_cc_unit "$rel" "$obj" "$copy"
}

# lkpi_fake_gpu_driver <tree> <driver-obj-dir> <out.o> <work-dir>
lkpi_fake_gpu_driver() {
	local tree=$1 objs=$4/objs wedged='s/= intel_gt_terminally_wedged(\(to_gt(i915)\|ce->engine->gt\));/= 0;/'
	rm -rf "$objs"; mkdir -p "$4"; cp -r "$2" "$objs"
	# A submitted request is complete at once.
	lkpi_fake_gpu_unit "$tree" "$4" "$objs" gt/intel_execlists_submission.c \
		'/^static void execlists_submit_request(/,/spin_lock_irqsave/ s|/\* Will be called from irq-context.*\*/|i915_request_submit(request); i915_request_mark_complete(request); intel_engine_signal_breadcrumbs(engine); return;|' &&
	# Engine start and reset need hardware that answers; without them the driver declares itself dead.
	lkpi_fake_gpu_unit "$tree" "$4" "$objs" gt/intel_gt.c \
		's/err = __engines_verify_workarounds(gt);/err = 0;/; s/err = intel_gt_resume(gt);/err = 0;/' &&
	lkpi_fake_gpu_unit "$tree" "$4" "$objs" gt/intel_reset.c 's/int ret = -ETIMEDOUT;/int ret = 0; if (gt) return 0;/' &&
	lkpi_fake_gpu_unit "$tree" "$4" "$objs" gem/i915_gem_context.c "$wedged" &&
	lkpi_fake_gpu_unit "$tree" "$4" "$objs" gem/i915_gem_execbuffer.c "$wedged" &&
	ld -r -o "$3" "$objs"/*.o
}
