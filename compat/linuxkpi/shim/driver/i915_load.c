// SPDX-License-Identifier: GPL-2.0-only
// Engine busy times of the unmodified i915 for the kernel's /proc/gpu. Compiled like a unit of the driver, because the
// counters are only reachable through its own headers (its perf export, i915_pmu.c, needs a perf subsystem).
#include "gt/intel_engine.h"
#include "gt/intel_engine_user.h"
#include "i915_drv.h"
#include <osum/drmrt.h>
#include <osum/osum_if.h>

void lkpi_driver_gpu_load(struct drm_device *dev, struct osum_gpu_load *load)
{
	struct drm_i915_private *i915 = to_i915(dev);
	unsigned int engines[OSUM_GPU_CLASSES] = { 0 };
	struct intel_engine_cs *engine;
	ktime_t now = ktime_get();
	unsigned int class;

	load->device = to_pci_dev(dev->dev)->device;
	for_each_uabi_engine(engine, i915) {
		class = engine->uabi_class;
		if (class >= OSUM_GPU_CLASSES)
			continue;
		load->busy_ns[class] += ktime_to_ns(intel_engine_get_busy_time(engine, &now));
		engines[class]++;
	}
	for (class = 0; class < OSUM_GPU_CLASSES; class++) {
		if (engines[class])
			load->busy_ns[class] = div_u64(load->busy_ns[class], engines[class]);
	}
	load->now_ns = ktime_to_ns(now);
}
