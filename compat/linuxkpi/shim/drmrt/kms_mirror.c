// SPDX-License-Identifier: GPL-2.0-only
// Mirroring: the other CRTCs scan out the screen's own buffer through their plane scaler, so the kernel paints once and every
// output shows it. The mode keeps its aspect ratio; what is left over stays black (the CRTC background).
#include <drm/drm_atomic.h>
#include <drm/drm_atomic_uapi.h>
#include <drm/drm_client.h>
#include <drm/drm_connector.h>
#include <drm/drm_crtc.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_framebuffer.h>
#include <drm/drm_modes.h>
#include <drm/drm_modeset_lock.h>
#include <drm/drm_plane.h>
#include <linux/printk.h>
#include <osum/kmsfit.h>
#include <osum/kmsheads.h>

static int place_screen(struct drm_atomic_state *state, const struct drm_mode_set *set, struct drm_framebuffer *fb)
{
	struct drm_plane_state *plane = drm_atomic_get_plane_state(state, set->crtc->primary);
	struct lkpi_kms_rect r = lkpi_kms_fit(fb->width, fb->height, set->mode->hdisplay, set->mode->vdisplay);

	if (IS_ERR(plane))
		return PTR_ERR(plane);
	drm_atomic_set_fb_for_plane(plane, fb);
	/* Source rectangles are 16.16 fixed point. */
	plane->src_x = 0;
	plane->src_y = 0;
	plane->src_w = fb->width << 16;
	plane->src_h = fb->height << 16;
	plane->crtc_x = r.x;
	plane->crtc_y = r.y;
	plane->crtc_w = r.width;
	plane->crtc_h = r.height;
	return 0;
}

static bool other_output(const struct drm_mode_set *set, const struct drm_mode_set *primary)
{
	return set != primary && set->mode && set->num_connectors;
}

static int commit_mirrors(struct drm_client_dev *client, const struct drm_mode_set *primary, struct drm_framebuffer *fb,
			  struct drm_modeset_acquire_ctx *ctx)
{
	struct drm_atomic_state *state = drm_atomic_state_alloc(client->dev);
	const struct drm_mode_set *set;
	int ret = 0;

	if (!state)
		return -ENOMEM;
	state->acquire_ctx = ctx;
	for (set = client->modesets; !ret && set->crtc; set++) {
		if (other_output(set, primary))
			ret = place_screen(state, set, fb);
	}
	if (!ret)
		ret = drm_atomic_commit(state);
	drm_atomic_state_put(state);
	return ret;
}

static void report_mirrors(struct drm_client_dev *client, const struct drm_mode_set *primary, struct drm_framebuffer *fb)
{
	const struct drm_mode_set *set;

	for (set = client->modesets; set->crtc; set++) {
		if (other_output(set, primary)) {
			struct lkpi_kms_rect r = lkpi_kms_fit(fb->width, fb->height, set->mode->hdisplay, set->mode->vdisplay);

			_printk("lkpi: connector %s mirrors the screen, %ux%u as %ux%u at %u,%u\n", set->connectors[0]->name,
				fb->width, fb->height, r.width, r.height, r.x, r.y);
		}
	}
}

bool lkpi_kms_mirror(struct drm_client_dev *client, const struct drm_mode_set *primary, struct drm_framebuffer *fb)
{
	struct drm_modeset_acquire_ctx ctx;
	const struct drm_mode_set *set;
	bool wanted = false;
	int ret;

	for (set = client->modesets; set->crtc; set++)
		wanted |= other_output(set, primary);
	if (!wanted)
		return false;
	DRM_MODESET_LOCK_ALL_BEGIN(client->dev, ctx, 0, ret);
	ret = commit_mirrors(client, primary, fb, &ctx);
	DRM_MODESET_LOCK_ALL_END(client->dev, ctx, ret);
	if (ret) {
		_printk("lkpi: mirroring refused (%d), external outputs keep the test card\n", ret);
		return false;
	}
	report_mirrors(client, primary, fb);
	return true;
}
