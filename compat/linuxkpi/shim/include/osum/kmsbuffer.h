/* SPDX-License-Identifier: GPL-2.0-only */
/* A scan-out buffer the kernel paints into (shim/drmrt/kms_buffer.c). */
#ifndef OSUM_KMSBUFFER_H
#define OSUM_KMSBUFFER_H

#include <linux/iosys-map.h>
#include <linux/types.h>

struct dma_buf;
struct dma_buf_attachment;
struct drm_client_buffer;
struct drm_client_dev;
struct sg_table;

struct lkpi_kms_buffer {
	struct drm_client_buffer *client_buffer;
	struct dma_buf *exported;
	bool pinned;
	/* Device memory is reached through the driver's own mapping, system memory through ram_view. */
	struct iosys_map device_map;
	struct dma_buf_attachment *attachment;
	struct sg_table *pages;
	void *ram_view;
	u8 *base;
};

int lkpi_kms_buffer_create(struct drm_client_dev *client, struct lkpi_kms_buffer *buf, u32 width, u32 height, u32 format);
/* Only after the commit that shows the buffer: it moves the buffer to where the CRTC reads it (VRAM) and pins it there, a mapping
 * made before would pin it elsewhere. */
int lkpi_kms_buffer_map(struct drm_client_dev *client, struct lkpi_kms_buffer *buf);
void lkpi_kms_buffer_destroy(struct lkpi_kms_buffer *buf);

#endif
