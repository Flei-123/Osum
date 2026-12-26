// SPDX-License-Identifier: GPL-2.0-only
// The pointer on the cursor plane of a Linux KMS driver. One commit shows the plane with a buffer the kernel draws the pointer
// into (k_cursor_attach); after that the kernel only places it. A commit per movement would wait for the module and for the
// next frame, so the driver places it itself (lkpi_driver_hooks.place_cursor); without that hook the kernel paints the pointer.
#include <drm/drm_client.h>
#include <drm/drm_crtc.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_framebuffer.h>
#include <drm/drm_modeset_lock.h>
#include <drm/drm_plane.h>
#include <osum/drmrt.h>
#include <osum/kmsbuffer.h>
#include <osum/osum_if.h>

#define CURSOR_SIDE OSUM_CURSOR_SIDE
/* Source rectangles are 16.16 fixed point. */
#define SRC_SIDE (CURSOR_SIDE << 16)

static struct lkpi_kms_buffer image;
static struct drm_crtc *shown_on;

static int show_plane(struct drm_crtc *crtc, struct drm_framebuffer *fb)
{
	struct drm_plane *plane = crtc->cursor;
	struct drm_modeset_acquire_ctx ctx;
	int ret;

	DRM_MODESET_LOCK_ALL_BEGIN(crtc->dev, ctx, 0, ret);
	ret = plane->funcs->update_plane(plane, crtc, fb, 0, 0, CURSOR_SIDE, CURSOR_SIDE, 0, 0, SRC_SIDE, SRC_SIDE, &ctx);
	DRM_MODESET_LOCK_ALL_END(crtc->dev, ctx, ret);
	return ret;
}

/* Called by the kernel from any core, with interrupts off and without the lock that serializes the module: only register writes. */
static void place(u64 x, u64 y, u64 visible)
{
	/* A process that drives the display itself owns the plane. */
	if (!shown_on->dev->master)
		lkpi_driver_hooks_get()->place_cursor(shown_on, (int)x, (int)y, visible != 0);
}

static int light_up_cursor(struct drm_client_dev *client, struct drm_crtc *crtc)
{
	int ret = lkpi_kms_buffer_create(client, &image, CURSOR_SIDE, CURSOR_SIDE, DRM_FORMAT_ARGB8888);

	if (ret)
		return ret;
	ret = show_plane(crtc, image.client_buffer->fb);
	if (ret)
		return ret;
	return lkpi_kms_buffer_map(client, &image);
}

/* Failing is no reason to give the display up. */
void lkpi_kms_cursor_attach(struct drm_client_dev *client, struct drm_crtc *crtc)
{
	int ret;

	if (!crtc->cursor || !lkpi_driver_hooks_get()->place_cursor)
		return;
	ret = light_up_cursor(client, crtc);
	if (ret) {
		_printk("lkpi: cursor plane failed %d\n", ret);
		lkpi_kms_buffer_destroy(&image);
		return;
	}
	shown_on = crtc;
	place(0, 0, false);
	if (!k_cursor_attach((unsigned long)image.base, (unsigned long)place)) {
		shown_on = NULL;
		lkpi_kms_buffer_destroy(&image);
		return;
	}
	_printk("lkpi: cursor plane attached\n");
}

void lkpi_kms_cursor_detach(void)
{
	if (!shown_on)
		return;
	k_cursor_detach();
	shown_on = NULL;
	lkpi_kms_buffer_destroy(&image);
}
