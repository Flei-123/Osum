// SPDX-License-Identifier: GPL-2.0-only
// Buffers the display scans out and the kernel paints without calling back (kms_client.c, kms_cursor.c): a client framebuffer
// with a write-combined CPU view.
#include <drm/drm_client.h>
#include <drm/drm_device.h>
#include <drm/drm_gem.h>
#include <drm/drm_prime.h>
#include <linux/dma-buf.h>
#include <linux/dma-resv.h>
#include <linux/err.h>
#include <linux/fcntl.h>
#include <linux/mm.h>
#include <linux/scatterlist.h>
#include <linux/slab.h>
#include <linux/vmalloc.h>
#include <osum/kmsbuffer.h>

int lkpi_kms_buffer_create(struct drm_client_dev *client, struct lkpi_kms_buffer *buf, u32 width, u32 height, u32 format)
{
	struct drm_client_buffer *created = drm_client_framebuffer_create(client, width, height, format);

	if (IS_ERR(created))
		return (int)PTR_ERR(created);
	buf->client_buffer = created;
	return 0;
}

/* Pinned for as long as it is mapped: VRAM drivers move unpinned buffers. */
static int map_device_memory(struct lkpi_kms_buffer *buf)
{
	struct drm_gem_object *gem = buf->client_buffer->gem;
	int ret;

	dma_resv_lock(gem->resv, NULL);
	ret = gem->funcs->pin ? gem->funcs->pin(gem) : 0;
	buf->pinned = !ret && gem->funcs->pin;
	if (!ret)
		ret = dma_buf_vmap(buf->exported, &buf->device_map);
	if (!ret && !buf->device_map.is_iomem)
		dma_buf_vunmap(buf->exported, &buf->device_map);
	dma_resv_unlock(gem->resv);
	if (ret || !buf->device_map.is_iomem)
		return ret;
	/* The module maps device memory like RAM, so its address is a plain one. */
	buf->base = (u8 __force *)buf->device_map.vaddr_iomem;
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
static int map_system_memory(struct drm_device *dev, struct lkpi_kms_buffer *buf)
{
	buf->attachment = dma_buf_attach(buf->exported, dev->dev);
	if (IS_ERR(buf->attachment)) {
		int ret = (int)PTR_ERR(buf->attachment);

		buf->attachment = NULL;
		return ret;
	}
	buf->pages = dma_buf_map_attachment_unlocked(buf->attachment, DMA_TO_DEVICE);
	if (IS_ERR(buf->pages)) {
		int ret = (int)PTR_ERR(buf->pages);

		buf->pages = NULL;
		return ret;
	}
	buf->ram_view = map_write_combined(buf->pages, (unsigned int)(buf->exported->size >> PAGE_SHIFT));
	buf->base = buf->ram_view;
	return buf->base ? 0 : -ENOMEM;
}

/* Nothing of the buffer may stay in the CPU's caches: a line written back later would land on top of what is painted. */
static int write_back_caches(struct dma_buf *exported)
{
	int ret = dma_buf_begin_cpu_access(exported, DMA_TO_DEVICE);

	return ret ? ret : dma_buf_end_cpu_access(exported, DMA_TO_DEVICE);
}

/* The CPU view goes through dma-buf, which every exporter implements: i915 has no drm_gem_object_funcs.vmap. */
int lkpi_kms_buffer_map(struct drm_client_dev *client, struct lkpi_kms_buffer *buf)
{
	struct drm_gem_object *gem = buf->client_buffer->gem;
	struct dma_buf *exported = gem->funcs->export ? gem->funcs->export(gem, O_RDWR) : drm_gem_prime_export(gem, O_RDWR);
	int ret;

	if (IS_ERR(exported))
		return (int)PTR_ERR(exported);
	buf->exported = exported;
	ret = write_back_caches(exported);
	if (!ret)
		ret = map_device_memory(buf);
	if (!ret && !buf->base)
		ret = map_system_memory(client->dev, buf);
	return ret;
}

static void unmap_buffer(struct lkpi_kms_buffer *buf)
{
	struct drm_gem_object *gem = buf->client_buffer->gem;

	if (!buf->exported)
		return;
	vunmap(buf->ram_view);
	if (buf->pages)
		dma_buf_unmap_attachment_unlocked(buf->attachment, buf->pages, DMA_TO_DEVICE);
	if (buf->attachment)
		dma_buf_detach(buf->exported, buf->attachment);
	dma_resv_lock(gem->resv, NULL);
	if (buf->device_map.is_iomem)
		dma_buf_vunmap(buf->exported, &buf->device_map);
	if (buf->pinned)
		gem->funcs->unpin(gem);
	dma_resv_unlock(gem->resv);
	dma_buf_put(buf->exported);
}

void lkpi_kms_buffer_destroy(struct lkpi_kms_buffer *buf)
{
	if (!buf->client_buffer)
		return;
	unmap_buffer(buf);
	drm_client_framebuffer_delete(buf->client_buffer);
	memset(buf, 0, sizeof(*buf));
}
