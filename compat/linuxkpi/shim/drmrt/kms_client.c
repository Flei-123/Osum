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
#include <drm/drm_gem.h>
#include <drm/drm_mode_config.h>
#include <drm/drm_modes.h>
#include <drm/drm_prime.h>
#include <linux/dma-buf.h>
#include <linux/dma-resv.h>
#include <linux/err.h>
#include <linux/fcntl.h>
#include <linux/iosys-map.h>
#include <linux/mm.h>
#include <linux/scatterlist.h>
#include <linux/slab.h>
#include <linux/vmalloc.h>
#include <osum/drmrt.h>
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
	struct drm_client_buffer *buffer;
	struct dma_buf *exported;
	bool pinned;
	/* Device memory is reached through the driver's own mapping, system memory through ram_view. */
	struct iosys_map device_map;
	struct dma_buf_attachment *attachment;
	struct sg_table *pages;
	void *ram_view;
	u8 *base;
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
		volatile u32 *row = (volatile u32 *)(kms->base + y * kms->pitch);

		for (x = 0; x < kms->width; x++)
			row[x] = card_color(kms, x, y);
	}
}

/* Pinned for as long as it is mapped: VRAM drivers move unpinned buffers. */
static int map_device_memory(struct kms_client *kms)
{
	struct drm_gem_object *gem = kms->buffer->gem;
	int ret;

	dma_resv_lock(gem->resv, NULL);
	ret = gem->funcs->pin ? gem->funcs->pin(gem) : 0;
	kms->pinned = !ret && gem->funcs->pin;
	if (!ret)
		ret = dma_buf_vmap(kms->exported, &kms->device_map);
	if (!ret && !kms->device_map.is_iomem)
		dma_buf_vunmap(kms->exported, &kms->device_map);
	dma_resv_unlock(gem->resv);
	if (ret || !kms->device_map.is_iomem)
		return ret;
	/* The module maps device memory like RAM, so its address is a plain one. */
	kms->base = (u8 __force *)kms->device_map.vaddr_iomem;
	return 0;
}

static void *map_write_combined(struct sg_table *table, unsigned int count)
{
	struct page **pages = kvmalloc_array(count, sizeof(*pages), GFP_KERNEL);
	void *view = NULL;

	if (!pages)
		return NULL;
	if (!drm_prime_sg_to_page_array(table, pages, count))
		view = vmap(pages, count, VM_MAP, pgprot_writecombine(PAGE_KERNEL));
	kvfree(pages);
	return view;
}

/* The exporter's own mapping of system memory is cached, and display hardware does not look into the CPU's caches. */
static int map_system_memory(struct kms_client *kms)
{
	kms->attachment = dma_buf_attach(kms->exported, kms->client.dev->dev);
	if (IS_ERR(kms->attachment)) {
		int ret = (int)PTR_ERR(kms->attachment);

		kms->attachment = NULL;
		return ret;
	}
	kms->pages = dma_buf_map_attachment_unlocked(kms->attachment, DMA_TO_DEVICE);
	if (IS_ERR(kms->pages)) {
		int ret = (int)PTR_ERR(kms->pages);

		kms->pages = NULL;
		return ret;
	}
	kms->ram_view = map_write_combined(kms->pages, (unsigned int)(kms->exported->size >> PAGE_SHIFT));
	kms->base = kms->ram_view;
	return kms->base ? 0 : -ENOMEM;
}

/* Nothing of the buffer may stay in the CPU's caches: a line written back later would land on top of what is painted. */
static int write_back_caches(struct dma_buf *buf)
{
	int ret = dma_buf_begin_cpu_access(buf, DMA_TO_DEVICE);

	return ret ? ret : dma_buf_end_cpu_access(buf, DMA_TO_DEVICE);
}

/* The CPU view goes through dma-buf, which every exporter implements: i915 has no drm_gem_object_funcs.vmap. */
static int map_buffer(struct kms_client *kms)
{
	struct drm_gem_object *gem = kms->buffer->gem;
	struct dma_buf *buf = gem->funcs->export ? gem->funcs->export(gem, O_RDWR) : drm_gem_prime_export(gem, O_RDWR);
	int ret;

	if (IS_ERR(buf))
		return (int)PTR_ERR(buf);
	kms->exported = buf;
	ret = write_back_caches(buf);
	if (!ret)
		ret = map_device_memory(kms);
	if (!ret && !kms->base)
		ret = map_system_memory(kms);
	return ret;
}

static void unmap_buffer(struct kms_client *kms)
{
	struct drm_gem_object *gem = kms->buffer->gem;

	if (!kms->exported)
		return;
	vunmap(kms->ram_view);
	if (kms->pages)
		dma_buf_unmap_attachment_unlocked(kms->attachment, kms->pages, DMA_TO_DEVICE);
	if (kms->attachment)
		dma_buf_detach(kms->exported, kms->attachment);
	dma_resv_lock(gem->resv, NULL);
	if (kms->device_map.is_iomem)
		dma_buf_vunmap(kms->exported, &kms->device_map);
	if (kms->pinned)
		gem->funcs->unpin(gem);
	dma_resv_unlock(gem->resv);
	dma_buf_put(kms->exported);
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
	kms->buffer = drm_client_framebuffer_create(&kms->client, kms->width, kms->height, DRM_FORMAT_XRGB8888);
	if (IS_ERR(kms->buffer)) {
		ret = (int)PTR_ERR(kms->buffer);
		kms->buffer = NULL;
		return ret;
	}
	kms->pitch = kms->buffer->fb->pitches[0];
	modeset->fb = kms->buffer->fb;
	/* The commit moves the buffer to where the CRTC reads it (VRAM) and pins it there; a mapping made before would pin it elsewhere. */
	ret = drm_client_modeset_commit(&kms->client);
	if (ret)
		return ret;
	ret = map_buffer(kms);
	if (!ret)
		ret = lkpi_intel_front_writes(&kms->client, kms->buffer->gem);
	if (!ret)
		paint_card(kms);
	return ret;
}

static void kms_client_free(struct kms_client *kms)
{
	if (kms->attached)
		(void)k_panel_detach();
	if (kms->buffer) {
		unmap_buffer(kms);
		drm_client_framebuffer_delete(kms->buffer);
	}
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
	kms->attached = k_panel_attach((unsigned long)kms->base, kms->width, kms->height, kms->pitch) != 0;
	_printk("lkpi: panel %s\n", kms->attached ? "attached" : "refused");
	if (!kms->attached) {
		kms_client_free(kms);
		return -EBUSY;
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
