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
#include <osum/kmsheads.h>
#include <osum/osum_if.h>

#define MINORS_SCANNED 64U

struct kms_client {
	struct drm_client_dev client;
	struct lkpi_kms_buffer screen;
	struct drm_crtc *crtc;
	u32 width;
	u32 height;
	u32 pitch;
	bool attached;
	struct lkpi_kms_heads heads;
	unsigned long connected;
};

/* Puts the kernel's screen on the primary output and commits; an output the hardware refuses must not take the screen down. */
static int show(struct kms_client *kms, struct drm_mode_set *modeset)
{
	int ret;

	modeset->fb = kms->screen.client_buffer->fb;
	lkpi_kms_heads_fill(&kms->client, &kms->heads, modeset);
	ret = drm_client_modeset_commit(&kms->client);
	if (ret) {
		_printk("lkpi: mode set with all outputs refused (%d), keeping the screen only\n", ret);
		lkpi_kms_heads_darken(&kms->client, &kms->heads, modeset);
		ret = drm_client_modeset_commit(&kms->client);
	}
	return ret;
}

static int probe_outputs(struct kms_client *kms)
{
	struct drm_mode_config *config = &kms->client.dev->mode_config;
	int ret = drm_client_modeset_probe(&kms->client, config->max_width, config->max_height);

	kms->connected = lkpi_kms_connected(kms->client.dev);
	return ret;
}

static int light_up(struct kms_client *kms)
{
	struct drm_mode_set *modeset;
	int ret = probe_outputs(kms);

	if (ret)
		return ret;
	modeset = lkpi_kms_primary(&kms->client);
	if (!modeset)
		return -ENODEV;
	kms->width = modeset->mode->hdisplay;
	kms->height = modeset->mode->vdisplay;
	kms->crtc = modeset->crtc;
	ret = lkpi_kms_buffer_create(&kms->client, &kms->screen, kms->width, kms->height, DRM_FORMAT_XRGB8888);
	if (ret)
		return ret;
	kms->pitch = kms->screen.client_buffer->fb->pitches[0];
	ret = show(kms, modeset);
	if (ret)
		return ret;
	ret = lkpi_kms_buffer_map(&kms->client, &kms->screen);
	if (!ret) {
		lkpi_kms_paint_card(kms->screen.base, kms->pitch, kms->width, kms->height);
		lkpi_kms_heads_paint(&kms->client, &kms->heads);
	}
	return ret;
}

/*
 * The last step after show(), at start and on hotplug. i915 turns PSR and FBC back on with every commit that touches the
 * panel's pipe, and the panel then stays on a stale copy: report the CPU writes after the last commit, and commit nothing later.
 * The cursor plane exists on the screen's CRTC only, a mirror would miss the pointer: then the kernel paints it instead.
 * `modeset` is NULL when the outputs were refused and there is nothing to add.
 */
static int settle(struct kms_client *kms, const struct drm_mode_set *modeset)
{
	if (modeset && !lkpi_kms_mirror(&kms->client, modeset, kms->screen.client_buffer->fb))
		lkpi_kms_cursor_attach(&kms->client, kms->crtc);
	return lkpi_intel_front_writes(&kms->client, kms->screen.client_buffer->gem);
}

/* Plug and unplug: the screen keeps its buffer and mode, only the other outputs are set up anew. */
static int kms_client_hotplug(struct drm_client_dev *client)
{
	struct kms_client *kms = container_of(client, struct kms_client, client);
	struct drm_mode_set *modeset;
	int ret;

	if (lkpi_kms_connected(client->dev) == kms->connected)
		return 0;
	lkpi_kms_heads_destroy(&kms->heads);
	ret = probe_outputs(kms);
	modeset = ret ? NULL : lkpi_kms_primary(client);
	if (!modeset || modeset->mode->hdisplay != kms->width || modeset->mode->vdisplay != kms->height) {
		_printk("lkpi: hotplug ignored, the screen's output is gone or changed its mode\n");
		return 0;
	}
	lkpi_kms_cursor_detach();
	kms->crtc = modeset->crtc;
	ret = show(kms, modeset);
	if (!ret)
		lkpi_kms_heads_paint(client, &kms->heads);
	ret = settle(kms, ret ? NULL : modeset);
	if (ret)
		_printk("lkpi: panel may keep a stale picture (%d)\n", ret);
	lkpi_kms_report(client);
	return 0;
}

static void kms_client_free(struct kms_client *kms)
{
	lkpi_kms_cursor_detach();
	if (kms->attached)
		(void)k_panel_detach();
	lkpi_kms_heads_destroy(&kms->heads);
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
	.hotplug = kms_client_hotplug,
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
	lkpi_kms_report(&kms->client);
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
	ret = settle(kms, lkpi_kms_primary(&kms->client));
	if (ret) {
		_printk("lkpi: modeset failed %d\n", ret);
		kms_client_free(kms);
		return ret;
	}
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
