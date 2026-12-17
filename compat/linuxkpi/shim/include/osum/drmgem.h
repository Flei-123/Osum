/* SPDX-License-Identifier: GPL-2.0-only */
/* GEM API of the kernel core under the Linux names (shim/drmrt/gem.c): how a DRM driver module hooks into the bridge. */
#ifndef OSUM_DRMGEM_H
#define OSUM_DRMGEM_H

#include <linux/types.h>

struct drm_gem_object;
struct lkpi_gem;
struct lkpi_gem_dev;

/*
 * Points the Linux GEM API at the generic core: buffers made by drm_gem_object_init() are created for <client> through <gdev>.
 * One backend drives the core at a time, so there is one binding. Returns -EBUSY when one exists already.
 */
int lkpi_drm_gem_bind(struct lkpi_gem_dev *gdev, u32 client);

/* Ends the binding; returns the number of GEM objects that were never released (leaked core buffers). */
u32 lkpi_drm_gem_unbind(void);

/* The core buffer behind an object made by drm_gem_object_init(); NULL for private objects (no storage of their own). */
struct lkpi_gem *lkpi_drm_gem_core(struct drm_gem_object *obj);

/* drm_internal.h of the DRM core declares these two, the framebuffer helpers call them; the definitions are in gem.c. */
bool drm_gem_object_handle_get_if_exists_unlocked(struct drm_gem_object *obj);
void drm_gem_object_handle_put_unlocked(struct drm_gem_object *obj);

#endif
