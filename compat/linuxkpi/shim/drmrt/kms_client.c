// SPDX-License-Identifier: GPL-2.0-only
// The kernel's display behind a Linux KMS driver: an in-kernel DRM client (the API fbdev emulation uses in Linux) lights up the
// preferred mode with one XRGB8888 buffer and offers it to the kernel as KMS backend (k_kms_register), which copies frames in.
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
#include <linux/fcntl.h>
#include <linux/iosys-map.h>
#include <linux/slab.h>
#include <osum/drmrt.h>
#include <osum/osum_if.h>

#define REFRESH_HZ 60ULL
#define CALL_ALIGN 16UL
#define BYTES_PER_PIXEL 4U
#define MINORS_SCANNED 64U

/* Test card shown until the kernel's first frame: a wrong channel order, pitch or offset is visible at once. */
#define BORDER 8U
#define COLOR_TL 0x00FF0000U
#define COLOR_TR 0x0000FF00U
#define COLOR_BL 0x000000FFU
#define COLOR_BR 0x00FFFFFFU
#define COLOR_BORDER 0x00FFFF00U

struct kms_client {
	struct drm_client_dev client;
	struct drm_client_buffer *buffer;
	struct dma_buf *scanout;
	struct iosys_map map;
	u8 *base;
	u32 width;
	u32 height;
	u32 pitch;
	bool registered;
};

/* The kernel has one display backend, so there is one client. */
static struct kms_client *active;

static void log_alignment(void)
{
	static bool logged;

	if (logged)
		return;
	logged = true;
	_printk("lkpi: kms op stack aligned=%d\n",
		((unsigned long)__builtin_frame_address(0) % CALL_ALIGN) == 0);
}

static u64 op_ready(u64 state)
{
	(void)state;
	return active != NULL;
}

static u64 op_width(u64 state)
{
	(void)state;
	return active ? active->width : 0;
}

static u64 op_height(u64 state)
{
	(void)state;
	return active ? active->height : 0;
}

static u64 op_refresh(u64 state)
{
	(void)state;
	return REFRESH_HZ;
}

static bool copy_row(u64 state, u64 shm, u64 src_off, u8 *dst, u64 count)
{
	u64 done = 0;

	while (done < count) {
		u64 off = src_off + done;
		u64 in_page = off % PAGE_SIZE;
		u64 chunk = min_t(u64, PAGE_SIZE - in_page, count - done);
		u64 frame = k_shm_frame(state, shm, off / PAGE_SIZE);

		if (!frame)
			return false;
		memcpy(dst + done, (const void *)(frame + in_page), chunk);
		done += chunk;
	}
	return true;
}

/*
 * CPU writes to the buffer are bracketed for the exporter (cache write-back for a display that does not snoop) and reported to
 * the driver (FBC, PSR). The kernel scans out only from DRM ioctls under its FS lock, so these driver calls are serialized like
 * any other module entry.
 */
static int end_draw(const struct kms_client *kms)
{
	int ret = dma_buf_end_cpu_access(kms->scanout, DMA_TO_DEVICE);

	return ret ? ret : drm_client_framebuffer_flush(kms->buffer, NULL);
}

static u64 op_scanout(u64 state, u64 shm, u64 w, u64 h, u64 pitch)
{
	u64 cols, rows, y;

	log_alignment();
	if (!active || dma_buf_begin_cpu_access(active->scanout, DMA_TO_DEVICE))
		return 0;
	cols = min_t(u64, w, active->width);
	rows = min_t(u64, h, active->height);
	for (y = 0; y < rows; y++) {
		if (!copy_row(state, shm, y * pitch, active->base + y * active->pitch, cols * BYTES_PER_PIXEL))
			break;
	}
	return !end_draw(active) && y == rows;
}

static void op_release(u64 state)
{
	(void)state;
}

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

static int show_card(const struct kms_client *kms)
{
	int ret = dma_buf_begin_cpu_access(kms->scanout, DMA_TO_DEVICE);

	if (ret)
		return ret;
	paint_card(kms);
	return end_draw(kms);
}

/* Pinned for as long as it is mapped: VRAM drivers move unpinned buffers. The caller holds the reservation lock. */
static int pin_and_map(struct drm_gem_object *gem, struct dma_buf *buf, struct iosys_map *map)
{
	int ret = gem->funcs->pin ? gem->funcs->pin(gem) : 0;

	if (ret)
		return ret;
	ret = dma_buf_vmap(buf, map);
	if (ret && gem->funcs->unpin)
		gem->funcs->unpin(gem);
	return ret;
}

/* The CPU view goes through dma-buf, which every exporter implements: i915 has no drm_gem_object_funcs.vmap. */
static int map_buffer(struct kms_client *kms)
{
	struct drm_gem_object *gem = kms->buffer->gem;
	struct dma_buf *buf = gem->funcs->export ? gem->funcs->export(gem, O_RDWR) : drm_gem_prime_export(gem, O_RDWR);
	int ret;

	if (IS_ERR(buf))
		return (int)PTR_ERR(buf);
	dma_resv_lock(gem->resv, NULL);
	ret = pin_and_map(gem, buf, &kms->map);
	dma_resv_unlock(gem->resv);
	if (ret) {
		dma_buf_put(buf);
		return ret;
	}
	kms->scanout = buf;
	/* The module maps device memory like RAM, so the I/O and the system variant of the map are both plain addresses. */
	kms->base = kms->map.is_iomem ? (u8 *)kms->map.vaddr_iomem : kms->map.vaddr;
	return 0;
}

static void unmap_buffer(struct kms_client *kms)
{
	struct drm_gem_object *gem = kms->buffer->gem;

	if (!kms->scanout)
		return;
	dma_resv_lock(gem->resv, NULL);
	dma_buf_vunmap(kms->scanout, &kms->map);
	if (gem->funcs->unpin)
		gem->funcs->unpin(gem);
	dma_resv_unlock(gem->resv);
	dma_buf_put(kms->scanout);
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
	return ret ? ret : show_card(kms);
}

static void kms_client_free(struct kms_client *kms)
{
	if (kms->registered)
		k_kms_unregister((unsigned long long)(unsigned long)kms);
	if (active == kms)
		active = NULL;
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

static bool register_backend(struct kms_client *kms)
{
	struct osum_kms_ops ops = {
		.ready = (unsigned long long)(unsigned long)op_ready,
		.width = (unsigned long long)(unsigned long)op_width,
		.height = (unsigned long long)(unsigned long)op_height,
		.refresh = (unsigned long long)(unsigned long)op_refresh,
		.scanout = (unsigned long long)(unsigned long)op_scanout,
		.release = (unsigned long long)(unsigned long)op_release,
		.tag = (unsigned long long)(unsigned long)kms,
	};

	active = kms;
	kms->registered = k_kms_register(&ops) != 0;
	return kms->registered;
}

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
	_printk("lkpi: kms backend %s\n", register_backend(kms) ? "registered" : "refused");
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
