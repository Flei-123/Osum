// SPDX-License-Identifier: GPL-2.0-only
// Entry of the DRM base module "linuxkpi": starts the runtime and the Linux modules linked into it (the DRM core and the display
// libraries every KMS driver uses). The drivers are modules of their own on top (../driver/drvmain.c).
#include <linux/kernel.h>
#include <linux/errno.h>
#include <osum/drmrt.h>
#include <osum/osum_if.h>
#include "../src/lkpi.h"

int lkpi_init_mipi_dsi_bus_init(void);
int lkpi_init_dp_aux_bus_init(void);
int lkpi_init_gpu_buddy_module_init(void);
int lkpi_init_drm_core_init(void);
int lkpi_init_drm_sched_fence_slab_init(void);
void lkpi_exit_dp_aux_bus_exit(void);
void lkpi_exit_gpu_buddy_module_exit(void);
void lkpi_exit_drm_core_exit(void);
void lkpi_exit_drm_sched_fence_slab_fini(void);

int lkpi_drm_base_init(u64 state) __asm__("module_init");
void lkpi_drm_base_exit(u64 state) __asm__("module_exit");

struct linux_module {
	const char *name;
	int (*init)(void);
	void (*exit)(void);
};

/* Linux order: initcall levels first (postcore, subsys), then module_init(). */
static const struct linux_module modules[] = {
	{ "drm_mipi_dsi", lkpi_init_mipi_dsi_bus_init, NULL },
	{ "drm_dp_aux_bus", lkpi_init_dp_aux_bus_init, lkpi_exit_dp_aux_bus_exit },
	{ "gpu_buddy", lkpi_init_gpu_buddy_module_init, lkpi_exit_gpu_buddy_module_exit },
	{ "drm", lkpi_init_drm_core_init, lkpi_exit_drm_core_exit },
	{ "drm_sched", lkpi_init_drm_sched_fence_slab_init, lkpi_exit_drm_sched_fence_slab_fini },
};

static void exit_modules(unsigned int count)
{
	while (count--)
		if (modules[count].exit)
			modules[count].exit();
}

static int init_modules(void)
{
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(modules); i++) {
		int rc = modules[i].init();

		if (rc) {
			_printk("lkpi: %s init failed %d\n", modules[i].name, rc);
			exit_modules(i);
			return rc;
		}
	}
	return 0;
}

int lkpi_drm_base_init(u64 state)
{
	int rc = lkpi_shim_start(state);

	if (!rc)
		rc = lkpi_xarray_init();
	if (!rc)
		rc = init_modules();
	if (rc)
		lkpi_shim_stop(state);
	return rc;
}

void lkpi_drm_base_exit(u64 state)
{
	exit_modules(ARRAY_SIZE(modules));
	lkpi_rcu_flush();
	lkpi_shim_stop(state);
}
