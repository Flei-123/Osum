// SPDX-License-Identifier: GPL-2.0-only
// Shim GEM objects as views of generic-core buffer objects (docs/GPU-PLAN.md 3.2, "GEM handle table: core").
#include <linux/kernel.h>
#include <linux/slab.h>
#include <osum/gembridge.h>

int lkpi_gem_dev_init(struct lkpi_gem_dev *dev, const struct lkpi_gc_ops *ops, void *core)
{
	if (!dev || !ops || !ops->gem_create || !ops->gem_close || !ops->gem_mmap_offset ||
	    !ops->prime_export || !ops->prime_import)
		return -EINVAL;
	dev->ops = ops;
	dev->core = core;
	dev->objects = NULL;
	dev->live = 0;
	return 0;
}

u32 lkpi_gem_dev_exit(struct lkpi_gem_dev *dev)
{
	u32 leaked = dev->live;

	dev->ops = NULL;
	dev->objects = NULL;
	dev->live = 0;
	return leaked;
}

static void link_object(struct lkpi_gem_dev *dev, struct lkpi_gem *obj)
{
	obj->dev = dev;
	obj->refs = 1;
	obj->next = dev->objects;
	dev->objects = obj;
	dev->live++;
}

static void unlink_object(struct lkpi_gem *obj)
{
	struct lkpi_gem **link = &obj->dev->objects;

	while (*link != obj)
		link = &(*link)->next;
	*link = obj->next;
	obj->dev->live--;
}

int lkpi_gem_create(struct lkpi_gem_dev *dev, u32 client, u64 size, u32 placement, struct lkpi_gem **out)
{
	struct lkpi_gem *obj;
	int rc;

	if (!size || !placement || (placement & ~LKPI_GEM_PLACE_KNOWN))
		return -EINVAL;
	obj = kzalloc(sizeof(*obj), GFP_KERNEL);
	if (!obj)
		return -ENOMEM;
	rc = dev->ops->gem_create(dev->core, client, size, placement, &obj->handle, &obj->id);
	if (rc) {
		kfree(obj);
		return rc;
	}
	obj->client = client;
	obj->size = size;
	obj->placement = placement;
	link_object(dev, obj);
	*out = obj;
	return 0;
}

struct lkpi_gem *lkpi_gem_get(struct lkpi_gem *obj)
{
	obj->refs++;
	return obj;
}

void lkpi_gem_put(struct lkpi_gem *obj)
{
	if (--obj->refs)
		return;
	/* The core handle goes first: an object that cannot be closed stays linked and shows up as a leak. */
	if (obj->dev->ops->gem_close(obj->dev->core, obj->client, obj->handle))
		return;
	unlink_object(obj);
	kfree(obj);
}

int lkpi_gem_mmap_offset(struct lkpi_gem *obj, u64 *offset)
{
	return obj->dev->ops->gem_mmap_offset(obj->dev->core, obj->client, obj->handle, offset);
}

int lkpi_gem_prime_export(struct lkpi_gem *obj, int *fd)
{
	int rc;

	/* One dma-buf per object: Linux caches it in obj->dma_buf, a second export must not take a second reference. */
	if (obj->exported) {
		*fd = obj->export_fd;
		return 0;
	}
	rc = obj->dev->ops->prime_export(obj->dev->core, obj->client, obj->handle, &obj->export_fd);
	if (rc)
		return rc;
	obj->exported = true;
	lkpi_gem_get(obj);
	*fd = obj->export_fd;
	return 0;
}

void lkpi_gem_prime_unexport(struct lkpi_gem *obj)
{
	if (!obj->exported)
		return;
	obj->exported = false;
	lkpi_gem_put(obj);
}

static struct lkpi_gem *find_by_id(struct lkpi_gem_dev *dev, u32 client, u64 id)
{
	struct lkpi_gem *obj;

	for (obj = dev->objects; obj; obj = obj->next)
		if (obj->id == id && obj->client == client)
			return obj;
	return NULL;
}

int lkpi_gem_prime_import(struct lkpi_gem_dev *dev, u32 client, int fd, struct lkpi_gem **out)
{
	struct lkpi_gem *obj;
	u32 handle;
	u64 id;
	u64 size;
	int rc;

	rc = dev->ops->prime_import(dev->core, client, fd, &handle, &id, &size);
	if (rc)
		return rc;
	obj = find_by_id(dev, client, id);
	if (obj) {
		/* Importing a buffer this client already holds: the extra core handle is not needed, the known object is returned. */
		if (handle != obj->handle)
			dev->ops->gem_close(dev->core, client, handle);
		*out = lkpi_gem_get(obj);
		return 0;
	}
	obj = kzalloc(sizeof(*obj), GFP_KERNEL);
	if (!obj) {
		dev->ops->gem_close(dev->core, client, handle);
		return -ENOMEM;
	}
	obj->client = client;
	obj->handle = handle;
	obj->id = id;
	obj->size = size;
	obj->placement = LKPI_GEM_PLACE_SYSTEM;
	obj->imported = true;
	link_object(dev, obj);
	*out = obj;
	return 0;
}
