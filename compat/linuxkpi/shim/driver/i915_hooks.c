// SPDX-License-Identifier: GPL-2.0-only
// What the shim has to ask the unmodified i915 (osum/drmrt.h). Compiled like a unit of the driver: the engine counters are only
// reachable through its own headers (its perf export, i915_pmu.c, needs a perf subsystem).
#include "display/intel_display_types.h"
#include "gt/intel_engine.h"
#include "gt/intel_engine_user.h"
#include "i915_drv.h"
#include <linux/uaccess.h>
#include <uapi/drm/i915_drm.h>
#include <osum/drmrt.h>
#include <osum/osum_if.h>

static void report_load(struct drm_device *dev, struct osum_gpu_load *load)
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

/* The one i915 ioctl whose timeout is relative; the driver itself writes back what is left after each attempt. */
static void restart_ioctl(unsigned int cmd, unsigned long arg, unsigned long long slept_ns)
{
	struct drm_i915_gem_wait __user *user = (void __user *)arg;
	s64 timeout_ns;

	if (cmd != DRM_IOCTL_I915_GEM_WAIT || copy_from_user(&timeout_ns, &user->timeout_ns, sizeof(timeout_ns)))
		return;
	timeout_ns = lkpi_timeout_left(timeout_ns, slept_ns);
	/* A page that is gone by now fails the ioctl itself. */
	if (copy_to_user(&user->timeout_ns, &timeout_ns, sizeof(timeout_ns)))
		return;
}

/* What intel_legacy_cursor_update() does to the hardware when only the position changes. The driver's state keeps the position,
 * so that a later commit puts the plane back there. */
static void place_cursor(struct drm_crtc *crtc, int x, int y, bool visible)
{
	struct intel_plane *plane = to_intel_plane(crtc->cursor);
	struct intel_plane_state *state = to_intel_plane_state(plane->base.state);
	const struct intel_crtc_state *crtc_state = to_intel_crtc_state(crtc->state);

	if (!crtc_state->hw.active || !state->uapi.visible)
		return;
	if (!visible) {
		plane->disable_arm(NULL, plane, crtc_state);
		return;
	}
	state->uapi.crtc_x = x;
	state->uapi.crtc_y = y;
	drm_rect_translate_to(&state->uapi.dst, x, y);
	plane->update_arm(NULL, plane, crtc_state, state);
}

const struct lkpi_driver_hooks lkpi_driver_hooks = {
	.gpu_load = report_load,
	.restart_ioctl = restart_ioctl,
	.place_cursor = place_cursor,
};
