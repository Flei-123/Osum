// SPDX-License-Identifier: GPL-2.0-only
// The kernel's display behind a Linux KMS driver: an in-kernel DRM client (the API fbdev emulation uses in Linux) lights up the
// preferred mode with one XRGB8888 buffer and hands its memory to the kernel as the panel (k_panel_attach). The kernel paints
// without calling back, so the CPU view is write-combined and the driver must scan the memory out as it is: drivers that
// need a damage report per frame (virtio-gpu, USB displays) do not work through this client.
#include <drm/drm_client.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_framebuffer.h>
#include <drm/drm_mode_config.h>
#include <drm/drm_modes.h>
#include <linux/err.h>
#include <linux/slab.h>
#include <osum/drmrt.h>
#include <osum/kmsbuffer.h>
#include <osum/osum_if.h>

#define MINORS_SCANNED 64U

/* Test card shown until the kernel's first frame, and what stays when nothing paints: a wrong channel order, pitch or offset is visible at once. */
#define BORDER 8U
#define COLOR_TL 0x00FF0000U
#define COLOR_TR 0x0000FF00U
#define COLOR_BL 0x000000FFU
#define COLOR_BR 0x00FFFFFFU
#define COLOR_BORDER 0x00FFFF00U

struct kms_client {
	struct drm_client_dev client;
	struct lkpi_kms_buffer screen;
	struct drm_crtc *crtc;
	u32 width;
	u32 height;
	u32 pitch;
	bool attached;
};

static u32 card_color(const struct kms_client *kms, u32 x, u32 y)
{
	if (x < BORDER || y < BORDER || x >= kms->width - BORDER || y >= kms->height - BORDER)
		return COLOR_BORDER;
	if (y < kms->height / 2)
		return x < kms->width / 2 ? COLOR_TL : COLOR_TR;
	return x < kms->width / 2 ? COLOR_BL : COLOR_BR;
}

static void paint_card(const struct kms_client *kms)
{
	u32 x, y;

	for (y = 0; y < kms->height; y++) {
		volatile u32 *row = (volatile u32 *)(kms->screen.base + y * kms->pitch);

		for (x = 0; x < kms->width; x++)
			row[x] = card_color(kms, x, y);
	}
}

static struct drm_mode_set *first_lit_modeset(struct drm_client_dev *client)
{
	struct drm_mode_set *modeset;

	for (modeset = client->modesets; modeset->crtc; modeset++) {
		if (modeset->mode && modeset->num_connectors)
			return modeset;
	}
	return NULL;
}

static int light_up(struct kms_client *kms)
{
	struct drm_mode_config *config = &kms->client.dev->mode_config;
	struct drm_mode_set *modeset;
	int ret = drm_client_modeset_probe(&kms->client, config->max_width, config->max_height);

	if (ret)
		return ret;
	modeset = first_lit_modeset(&kms->client);
	if (!modeset)
		return -ENODEV;
	kms->width = modeset->mode->hdisplay;
	kms->height = modeset->mode->vdisplay;
	kms->crtc = modeset->crtc;
	ret = lkpi_kms_buffer_create(&kms->client, &kms->screen, kms->width, kms->height, DRM_FORMAT_XRGB8888);
	if (ret)
		return ret;
	kms->pitch = kms->screen.client_buffer->fb->pitches[0];
	modeset->fb = kms->screen.client_buffer->fb;
	ret = drm_client_modeset_commit(&kms->client);
	if (ret)
		return ret;
	ret = lkpi_kms_buffer_map(&kms->client, &kms->screen);
	if (!ret)
		ret = lkpi_intel_front_writes(&kms->client, kms->screen.client_buffer->gem);
	if (!ret)
		paint_card(kms);
	return ret;
}

static void kms_client_free(struct kms_client *kms)
{
	lkpi_kms_cursor_detach();
	if (kms->attached)
		(void)k_panel_detach();
	lkpi_kms_buffer_destroy(&kms->screen);
	drm_client_release(&kms->client);
	kfree(kms);
}

static void kms_client_unregister(struct drm_client_dev *client)
{
	kms_client_free(container_of(client, struct kms_client, client));
}

static const struct drm_client_funcs kms_client_funcs = {
	.unregister = kms_client_unregister,
};

static int kms_client_setup(struct drm_device *dev)
{
	struct kms_client *kms = kzalloc(sizeof(*kms), GFP_KERNEL);
	int ret;

	if (!kms)
		return -ENOMEM;
	ret = drm_client_init(dev, &kms->client, "osum", &kms_client_funcs);
	if (ret) {
		kfree(kms);
		return ret;
	}
	ret = light_up(kms);
	if (ret) {
		_printk("lkpi: modeset failed %d\n", ret);
		kms_client_free(kms);
		return ret;
	}
	_printk("lkpi: modeset %ux%u ok\n", kms->width, kms->height);
	kms->attached = k_panel_attach((unsigned long)kms->screen.base, kms->width, kms->height, kms->pitch) != 0;
	_printk("lkpi: panel %s\n", kms->attached ? "attached" : "refused");
	if (!kms->attached) {
		kms_client_free(kms);
		return -EBUSY;
	}
	lkpi_kms_cursor_attach(&kms->client, kms->crtc);
	drm_client_register(&kms->client);
	return 0;
}

int lkpi_kms_client_attach(void)
{
	unsigned int id;

	for (id = 0; id < MINORS_SCANNED; id++) {
		struct drm_minor *minor = drm_minor_acquire(&drm_minors_xa, id);
		int ret;

		if (IS_ERR(minor))
			continue;
		ret = drm_core_check_feature(minor->dev, DRIVER_MODESET) ? kms_client_setup(minor->dev) : -ENODEV;
		drm_minor_release(minor);
		return ret;
	}
	return -ENODEV;
}
