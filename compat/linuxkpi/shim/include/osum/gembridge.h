/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef OSUM_GEMBRIDGE_H
#define OSUM_GEMBRIDGE_H

#include <linux/types.h>

/* Placement bits as the generic GPU core knows them (kernel/gfx/drm/gpucore/gcuapi.fi). */
#define LKPI_GEM_PLACE_SYSTEM 1U
#define LKPI_GEM_PLACE_VRAM 2U
#define LKPI_GEM_PLACE_KNOWN (LKPI_GEM_PLACE_SYSTEM | LKPI_GEM_PLACE_VRAM)

/*
 * The generic GPU core as a linuxkpi driver sees it. The kernel owns the handle table and the dma-buf
 * (PRIME) objects; a Linux drm_gem_object is only a shim-side view of one core buffer object. Every op
 * returns 0 or a negative errno. "id" is the core's global buffer identity: two handles of the same
 * buffer carry the same id, so an import of our own export finds the object it already knows.
 */
struct lkpi_gc_ops {
	int (*gem_create)(void *core, u32 client, u64 size, u32 placement, u32 *handle, u64 *id);
	int (*gem_close)(void *core, u32 client, u32 handle);
	int (*gem_mmap_offset)(void *core, u32 client, u32 handle, u64 *offset);
	int (*prime_export)(void *core, u32 client, u32 handle, int *fd);
	int (*prime_import)(void *core, u32 client, int fd, u32 *handle, u64 *id, u64 *size);
};

struct lkpi_gem;

struct lkpi_gem_dev {
	const struct lkpi_gc_ops *ops;
	void *core;
	struct lkpi_gem *objects;
	u32 live;
};

struct lkpi_gem {
	struct lkpi_gem_dev *dev;
	struct lkpi_gem *next;
	u64 id;
	u64 size;
	u32 client;
	u32 handle;
	u32 placement;
	u32 refs;
	int export_fd;
	bool exported;
	bool imported;
};

/* The kernel's generic GPU core behind the module ABI (drm_gc_kernel.c); pass it to lkpi_gem_dev_init() with core = state. */
extern const struct lkpi_gc_ops lkpi_gc_kernel_ops;
struct osum_gc_backend;
/* Registers the driver as the backend of the core (one at a time): 0 or -EBUSY. */
int lkpi_gc_backend_register(const struct osum_gc_backend *backend);
void lkpi_gc_backend_unregister(u64 tag);

int lkpi_gem_dev_init(struct lkpi_gem_dev *dev, const struct lkpi_gc_ops *ops, void *core);
/* Objects still alive: a driver that unloads with a non-zero count leaked core buffers. */
u32 lkpi_gem_dev_exit(struct lkpi_gem_dev *dev);

int lkpi_gem_create(struct lkpi_gem_dev *dev, u32 client, u64 size, u32 placement, struct lkpi_gem **out);
struct lkpi_gem *lkpi_gem_get(struct lkpi_gem *obj);
void lkpi_gem_put(struct lkpi_gem *obj);
int lkpi_gem_mmap_offset(struct lkpi_gem *obj, u64 *offset);
int lkpi_gem_prime_export(struct lkpi_gem *obj, int *fd);
/* The importer closed the dma-buf: drops the reference the export held. */
void lkpi_gem_prime_unexport(struct lkpi_gem *obj);
int lkpi_gem_prime_import(struct lkpi_gem_dev *dev, u32 client, int fd, struct lkpi_gem **out);

#endif
