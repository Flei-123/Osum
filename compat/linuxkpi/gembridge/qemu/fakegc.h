/* SPDX-License-Identifier: GPL-2.0-only */
/* The parts of the fake GPU driver: device (fakegc.c), engine (engine.c), self-checks (drmcheck.c, vblankcheck.c). */
#ifndef FAKEGC_H
#define FAKEGC_H

#include <drm/drm_device.h>
#include <drm/drm_ioctl.h>
#include <osum/gembridge.h>

struct fakegc {
	struct drm_device drm;
	struct lkpi_gem_dev core;
	struct drm_gem_object *ring;
};

/* A buffer in the generic core; the caller owns one reference. */
struct drm_gem_object *fakegc_bo_create(struct drm_device *dev, size_t size);

int fakegc_engine_register(void);
void fakegc_engine_unregister(void);

/*
 * The package is either a backend of the generic core (lkpi-fakegc: the core's ioctls own /dev/dri, the engine runs the jobs) or
 * a plain Linux render driver that serves /dev/dri itself (lkpi-fakeuapi, -DFAKEGC_UAPI: uapi.c, no backend).
 */
#ifdef FAKEGC_UAPI
extern const struct drm_ioctl_desc fakegc_uapi_ioctls[];
extern const unsigned int fakegc_uapi_ioctl_count;
/* Longer than the driver's init code runs, shorter than the guest script waits. */
#define FAKEGC_QUIET_WORK_MS 1500
void fakegc_uapi_start(void);
void fakegc_uapi_stop(void);
struct osum_gpu_load;
void fakegc_uapi_load(struct drm_device *dev, struct osum_gpu_load *load);
#endif

/* Uses the registered device like two programs that opened /dev/dri/card* would; logs one "lkpi: drmcheck <name> ok|FAIL" per check. */
void fakegc_drm_check(struct fakegc *gc);
void fakegc_vblank_check(struct device *parent);
void fakegc_check(bool passed, const char *name);

#endif
