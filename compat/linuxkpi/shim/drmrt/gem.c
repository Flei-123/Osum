// SPDX-License-Identifier: GPL-2.0-only
// GEM objects whose storage is a buffer of the generic GPU core (GPU plan 3.2). Everything else about GEM (handles, names, PRIME)
// is the unmodified drm_gem.c / drm_prime.c; what Linux has no notion of is an object another kernel component owns.
#include <linux/slab.h>
#include <drm/drm_device.h>
#include <drm/drm_gem.h>
#include <drm/drm_mm.h>
#include <drm/drm_vma_manager.h>
#include <osum/drmgem.h>
#include <osum/gembridge.h>

/* The side table that ties a Linux object to its core buffer: drivers embed drm_gem_object in their own structs, so there is no field for it. */
struct core_link {
	struct core_link *next;
	struct drm_gem_object *obj;
	struct lkpi_gem *core;
};

static struct lkpi_gem_dev *bridge;
static u32 bridge_client;
static struct core_link *links;

int lkpi_drm_gem_bind(struct lkpi_gem_dev *gdev, u32 client)
{
	if (bridge)
		return -EBUSY;
	bridge = gdev;
	bridge_client = client;
	return 0;
}

u32 lkpi_drm_gem_unbind(void)
{
	u32 leaked = 0;
	struct core_link *link;

	for (link = links; link; link = link->next)
		leaked++;
	bridge = NULL;
	return leaked;
}

struct lkpi_gem *lkpi_drm_gem_core(struct drm_gem_object *obj)
{
	struct core_link *link;

	for (link = links; link; link = link->next)
		if (link->obj == obj)
			return link->core;
	return NULL;
}

struct drm_gem_object *lkpi_drm_gem_at_offset(u64 offset)
{
	struct core_link *link;

	for (link = links; link; link = link->next)
		if (drm_vma_node_offset_addr(&link->obj->vma_node) == offset)
			return link->obj;
	return NULL;
}

static int link_core(struct drm_gem_object *obj, struct lkpi_gem *core)
{
	struct core_link *link = kzalloc(sizeof(*link), GFP_KERNEL);

	if (!link)
		return -ENOMEM;
	link->obj = obj;
	link->core = core;
	link->next = links;
	links = link;
	return 0;
}

static void unlink_core(struct drm_gem_object *obj)
{
	struct core_link **at = &links;

	while (*at && (*at)->obj != obj)
		at = &(*at)->next;
	if (*at) {
		struct core_link *gone = *at;

		*at = gone->next;
		lkpi_gem_put(gone->core);
		kfree(gone);
	}
}

/* The core hands out the mmap offset (the gc ioctls map by it). It is reserved in the device's offset manager, so the manager
 * never gives the same offset to an object of the driver's own. */
static int take_core_offset(struct drm_gem_object *obj, struct lkpi_gem *core)
{
	struct drm_vma_offset_manager *manager = obj->dev->vma_offset_manager;
	u64 offset;
	int rc = lkpi_gem_mmap_offset(core, &offset);

	if (rc)
		return rc;
	obj->vma_node.vm_node.start = offset >> PAGE_SHIFT;
	obj->vma_node.vm_node.size = obj->size >> PAGE_SHIFT;
	write_lock(&manager->vm_lock);
	rc = drm_mm_reserve_node(&manager->vm_addr_space_mm, &obj->vma_node.vm_node);
	write_unlock(&manager->vm_lock);
	return rc;
}

int lkpi_drm_gem_object_init(struct drm_device *dev, struct drm_gem_object *obj, size_t size)
{
	struct lkpi_gem *core;
	int rc;

	if (!bridge)
		return -ENODEV;
	rc = lkpi_gem_create(bridge, bridge_client, size, LKPI_GEM_PLACE_SYSTEM, &core);
	if (rc)
		return rc;
	rc = link_core(obj, core);
	if (rc) {
		lkpi_gem_put(core);
		return rc;
	}
	drm_gem_private_object_init(dev, obj, size);
	rc = take_core_offset(obj, core);
	if (rc)
		lkpi_drm_gem_object_release(obj);
	return rc;
}

void lkpi_drm_gem_object_release(struct drm_gem_object *obj)
{
	drm_gem_object_release(obj);
	unlink_core(obj);
}

int lkpi_drm_gem_dumb_map_offset(struct drm_file *file, struct drm_device *dev, u32 handle, u64 *offset)
{
	struct drm_gem_object *obj = drm_gem_object_lookup(file, handle);

	(void)dev;
	if (!obj)
		return -ENOENT;
	*offset = drm_vma_node_offset_addr(&obj->vma_node);
	drm_gem_object_put(obj);
	return 0;
}
