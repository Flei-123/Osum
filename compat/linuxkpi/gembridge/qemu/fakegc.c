// SPDX-License-Identifier: GPL-2.0-only
/*
 * Fake DRM driver for the gate gcbridge (tools/drm/gcbridge.sh). It drives no hardware, but it is built like a Linux GPU driver:
 * a drm_device on the unmodified Linux DRM core whose GEM objects live in buffers of the kernel's generic GPU core
 * (osum/drmgem.h), registered as that core's backend. The jobs are executed by engine.c.
 */
#include <linux/io.h>
#include <linux/module.h>
#include <linux/pci.h>
#include <linux/slab.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <drm/drm_mode.h>
#include <osum/drmgem.h>
#include "../../shim/src/lkpi.h"
#include <osum/drmrt.h>
#include "fakegc.h"

/* Owner id of the driver's own buffers; far above any file-descriptor client the core hands out. */
#define DRIVER_CLIENT 0x4C4BU
#define RING_BYTES 4096UL
#define QEMU_VENDOR 0x1b36
#define PCI_TESTDEV_DEVICE 0x0005
/* ivshmem-plain: the QEMU device whose large BAR is real memory, so it can stand in for a graphics aperture. */
#define IVSHMEM_VENDOR 0x1af4
#define IVSHMEM_DEVICE 0x1110
#define APERTURE_BAR 2
#define APERTURE_HEAD 0x4845414dU
#define APERTURE_TAIL 0x5441494cU

static void fakegc_bo_free(struct drm_gem_object *obj)
{
	lkpi_drm_gem_object_release(obj);
	kfree(obj);
}

static const struct drm_gem_object_funcs fakegc_bo_funcs = {
	.free = fakegc_bo_free,
};

struct drm_gem_object *fakegc_bo_create(struct drm_device *dev, size_t size)
{
	struct drm_gem_object *obj = kzalloc(sizeof(*obj), GFP_KERNEL);
	int rc;

	if (!obj)
		return ERR_PTR(-ENOMEM);
	obj->funcs = &fakegc_bo_funcs;
	rc = lkpi_drm_gem_object_init(dev, obj, PAGE_ALIGN(size));
	if (rc) {
		kfree(obj);
		return ERR_PTR(rc);
	}
	return obj;
}

static int fakegc_dumb_create(struct drm_file *file, struct drm_device *dev, struct drm_mode_create_dumb *args)
{
	struct drm_gem_object *obj;
	int rc;

	args->pitch = args->width * DIV_ROUND_UP(args->bpp, 8);
	args->size = PAGE_ALIGN((u64)args->pitch * args->height);
	obj = fakegc_bo_create(dev, args->size);
	if (IS_ERR(obj))
		return (int)PTR_ERR(obj);
	rc = drm_gem_handle_create(file, obj, &args->handle);
	/* The handle holds the object from here on. */
	drm_gem_object_put(obj);
	return rc;
}

DEFINE_DRM_GEM_FOPS(fakegc_fops);

static int backend_register(void)
{
#ifdef FAKEGC_UAPI
	return 0;
#else
	return fakegc_engine_register();
#endif
}

static void backend_unregister(void)
{
#ifdef FAKEGC_UAPI
	fakegc_uapi_stop();
#else
	fakegc_engine_unregister();
#endif
}

static struct drm_driver fakegc_drm = {
	.driver_features = DRIVER_GEM | DRIVER_RENDER | DRIVER_SYNCOBJ,
	.dumb_create = fakegc_dumb_create,
	.dumb_map_offset = lkpi_drm_gem_dumb_map_offset,
	.fops = &fakegc_fops,
	.name = "fakegc",
	.desc = "fake GPU on the generic core",
	.major = 1,
};

static u32 core_exit(struct fakegc *gc)
{
	(void)lkpi_drm_gem_unbind();
	return lkpi_gem_dev_exit(&gc->core);
}

static int core_init(struct fakegc *gc)
{
	int rc = lkpi_gem_dev_init(&gc->core, &lkpi_gc_kernel_ops, (void *)lkpi_kernel_state());

	if (rc)
		return rc;
	rc = lkpi_drm_gem_bind(&gc->core, DRIVER_CLIENT);
	if (rc)
		return rc;
	gc->ring = fakegc_bo_create(&gc->drm, RING_BYTES);
	if (!IS_ERR(gc->ring))
		return 0;
	core_exit(gc);
	return (int)PTR_ERR(gc->ring);
}

/* A graphics aperture is one large BAR (256 MiB on the Kaby Lake HP) that i915 maps in one piece: both ends must be reachable. */
static void aperture_check(struct pci_dev *pdev)
{
	resource_size_t size = pci_resource_len(pdev, APERTURE_BAR);
	u8 __iomem *map;

	if (!size)
		return;
	map = ioremap_wc(pci_resource_start(pdev, APERTURE_BAR), size);
	if (!map) {
		_printk("lkpi: gc aperture %llu MiB refused\n", (u64)size >> 20);
		return;
	}
	writel(APERTURE_HEAD, map);
	writel(APERTURE_TAIL, map + size - sizeof(u32));
	_printk("lkpi: gc aperture %llu MiB %s\n", (u64)size >> 20,
		readl(map) == APERTURE_HEAD && readl(map + size - sizeof(u32)) == APERTURE_TAIL ? "ok" : "broken");
}

static void report(struct fakegc *gc, struct pci_dev *pdev)
{
	struct lkpi_gem *ring = lkpi_drm_gem_core(gc->ring);

	/* Exercises k_ioremap_attr on a real BAR: the kernel logs the cache bits the window got (gate gcbridge). */
	_printk("lkpi: gc wc window %s\n", ioremap_wc(pci_resource_start(pdev, 0), pci_resource_len(pdev, 0)) ? "mapped" : "refused");
	_printk("lkpi: gc backend registered, ring bo handle %u id %llu offset %llx\n", ring->handle, ring->id,
		drm_vma_node_offset_addr(&gc->ring->vma_node));
}

static int fakegc_probe(struct pci_dev *pdev, const struct pci_device_id *id)
{
	struct fakegc *gc = devm_drm_dev_alloc(&pdev->dev, &fakegc_drm, struct fakegc, drm);
	int rc;

	if (IS_ERR(gc))
		return (int)PTR_ERR(gc);
#ifdef FAKEGC_PROBE_FAILS
	/* Gate drmfiles: the module teardown after a failed probe. */
	return -EIO;
#endif
	rc = core_init(gc);
	if (rc)
		return rc;
	rc = drm_dev_register(&gc->drm, 0);
	if (rc)
		goto fail_core;
	rc = backend_register();
	if (rc)
		goto fail_dev;
	pci_set_drvdata(pdev, gc);
	aperture_check(pdev);
	report(gc, pdev);
	fakegc_drm_check(gc);
	fakegc_vblank_check(&pdev->dev);
	return 0;
fail_dev:
	drm_dev_unregister(&gc->drm);
fail_core:
	drm_gem_object_put(gc->ring);
	core_exit(gc);
	_printk("lkpi: gc backend registration failed %d\n", rc);
	return rc;
}

static void fakegc_remove(struct pci_dev *pdev)
{
	struct fakegc *gc = pci_get_drvdata(pdev);

	backend_unregister();
	drm_dev_unregister(&gc->drm);
	drm_gem_object_put(gc->ring);
	_printk("lkpi: gc backend removed, %u buffers leaked\n", core_exit(gc));
}

static const struct pci_device_id fakegc_ids[] = {
	{ PCI_DEVICE(QEMU_VENDOR, PCI_TESTDEV_DEVICE) },
	{ PCI_DEVICE(IVSHMEM_VENDOR, IVSHMEM_DEVICE) },
	{ 0 },
};

static struct pci_driver fakegc_pci = {
	.name = "fakegc",
	.id_table = fakegc_ids,
	.probe = fakegc_probe,
	.remove = fakegc_remove,
};

static int fakegc_init(void)
{
#ifdef FAKEGC_UAPI
	fakegc_drm.ioctls = fakegc_uapi_ioctls;
	fakegc_drm.num_ioctls = (int)fakegc_uapi_ioctl_count;
	lkpi_driver_hooks_set(&fakegc_uapi_hooks);
	fakegc_uapi_start();
#endif
	return pci_register_driver(&fakegc_pci);
}

static void fakegc_exit(void)
{
	/* Gate drmfiles reads this line to see that a failed probe still tears the module down. */
	_printk("lkpi: gc driver exit\n");
	pci_unregister_driver(&fakegc_pci);
}

module_init(fakegc_init);
module_exit(fakegc_exit);
