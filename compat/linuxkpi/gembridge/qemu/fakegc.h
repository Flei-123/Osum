/* SPDX-License-Identifier: GPL-2.0-only */
/* The parts of the fake GPU driver: device (fakegc.c), engine (engine.c), self-checks (drmcheck.c, vblankcheck.c). */
#ifndef FAKEGC_H
#define FAKEGC_H

#include <drm/drm_device.h>
#include <osum/gembridge.h>

struct fakegc {
	struct drm_device drm;
	struct lkpi_gem_dev core;
	struct drm_gem_object *ring;
};

int fakegc_engine_register(void);
void fakegc_engine_unregister(void);

/* Uses the registered device like two programs that opened /dev/dri/card* would; logs one "lkpi: drmcheck <name> ok|FAIL" per check. */
void fakegc_drm_check(struct fakegc *gc);
void fakegc_vblank_check(struct device *parent);
void fakegc_check(bool passed, const char *name);

#endif
