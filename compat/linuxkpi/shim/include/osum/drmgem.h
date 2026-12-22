/* SPDX-License-Identifier: GPL-2.0-only */
/* GEM objects stored in buffers of the generic GPU core (shim/drmrt/gem.c), for DRM drivers that hand their buffers to the core. */
#ifndef OSUM_DRMGEM_H
#define OSUM_DRMGEM_H

#include <linux/types.h>

struct drm_device;
struct drm_file;
struct drm_gem_object;
struct lkpi_gem;
struct lkpi_gem_dev;

/*
 * Names the core the objects below live in: buffers are created for <client> through <gdev>.
 * One backend drives the core at a time, so there is one binding. Returns -EBUSY when one exists already.
 */
int lkpi_drm_gem_bind(struct lkpi_gem_dev *gdev, u32 client);

/* Ends the binding; returns the number of core-backed objects that were never released (leaked core buffers). */
u32 lkpi_drm_gem_unbind(void);

/* drm_gem_object_init() / drm_gem_object_release() for a core-backed object: a core buffer instead of a shmem file. */
int lkpi_drm_gem_object_init(struct drm_device *dev, struct drm_gem_object *obj, size_t size);
void lkpi_drm_gem_object_release(struct drm_gem_object *obj);

/* drm_driver.dumb_map_offset for such objects: the generic one would replace the core's offset with its own. */
int lkpi_drm_gem_dumb_map_offset(struct drm_file *file, struct drm_device *dev, u32 handle, u64 *offset);

/* The core buffer behind an object made by lkpi_drm_gem_object_init(); NULL for any other object. */
struct lkpi_gem *lkpi_drm_gem_core(struct drm_gem_object *obj);
/* The object whose core mmap offset this is, NULL when none. No reference is taken. */
struct drm_gem_object *lkpi_drm_gem_at_offset(u64 offset);

#endif
