// SPDX-License-Identifier: GPL-2.0-only
// The Linux vblank state machine on the shim's clock, timers and locks: one CRTC without hardware on a device of its own.
#include <linux/err.h>
#include <drm/drm_crtc.h>
#include <drm/drm_drv.h>
#include <drm/drm_mode_config.h>
#include <drm/drm_vblank.h>
#include "fakegc.h"

struct display {
	struct drm_device drm;
	struct drm_crtc crtc;
};

static int enables, disables;

static int count_enable(struct drm_crtc *crtc)
{
	enables++;
	return 0;
}

static void count_disable(struct drm_crtc *crtc)
{
	disables++;
}

static const struct drm_crtc_funcs crtc_funcs = {
	.enable_vblank = count_enable,
	.disable_vblank = count_disable,
};

static const struct drm_driver vblank_drm = {
	.driver_features = DRIVER_MODESET,
	.name = "fakegc-vblank",
};

static void run_checks(struct drm_crtc *crtc)
{
	u64 before;

	/* What a driver does at start: vblanks are off until the first modeset turns them on. */
	drm_crtc_vblank_reset(crtc);
	fakegc_check(drm_crtc_vblank_get(crtc) == -EINVAL, "vblank_refused_while_off");
	drm_crtc_vblank_on(crtc);
	fakegc_check(!drm_crtc_vblank_get(crtc) && enables == 1, "vblank_get_enables_the_interrupt");
	before = drm_crtc_vblank_count(crtc);
	fakegc_check(drm_crtc_handle_vblank(crtc) && drm_crtc_vblank_count(crtc) == before + 1, "vblank_interrupt_counts");
	drm_crtc_vblank_put(crtc);
	drm_crtc_vblank_off(crtc);
	fakegc_check(disables == 1, "vblank_off_disables_the_interrupt");
}

void fakegc_vblank_check(struct device *parent)
{
	struct display *display = devm_drm_dev_alloc(parent, &vblank_drm, struct display, drm);
	struct drm_crtc *crtc;

	if (IS_ERR(display) || drmm_mode_config_init(&display->drm) || drm_vblank_init(&display->drm, 1)) {
		fakegc_check(false, "vblank_setup");
		return;
	}
	crtc = &display->crtc;
	crtc->dev = &display->drm;
	crtc->funcs = &crtc_funcs;
	list_add_tail(&crtc->head, &display->drm.mode_config.crtc_list);
	run_checks(crtc);
	list_del(&crtc->head);
}
