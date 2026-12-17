// SPDX-License-Identifier: GPL-2.0-only
// The GEM API of drivers/gpu/drm/drm_gem.c under its Linux names, on the generic GPU core (GPU plan 3.2: drm_gem.c is one of the
// files the kernel core replaces). Same contracts and lock rules as Linux; what differs is the storage: drm_gem_object_init()
// makes a core buffer through the gembridge instead of a shmem file, and the mmap offset of such an object is the core's.
// The per-file handle table stays the Linux one (file->object_idr), because the kernel has no module ioctl dispatch yet.
// Not provided: flink names, the LRU helpers (msm/panfrost only), PRIME bookkeeping (the module ABI answers -ENOSYS).
#include <linux/idr.h>
#include <linux/slab.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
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

void drm_gem_private_object_init(struct drm_device *dev, struct drm_gem_object *obj, size_t size)
{
	BUG_ON((size & (PAGE_SIZE - 1)) != 0);

	obj->dev = dev;
	obj->filp = NULL;
	kref_init(&obj->refcount);
	obj->handle_count = 0;
	obj->size = size;
	dma_resv_init(&obj->_resv);
	if (!obj->resv)
		obj->resv = &obj->_resv;
	if (drm_core_check_feature(dev, DRIVER_GEM_GPUVA))
		drm_gem_gpuva_init(obj);
	drm_vma_node_reset(&obj->vma_node);
	INIT_LIST_HEAD(&obj->lru_node);
}

void drm_gem_private_object_fini(struct drm_gem_object *obj)
{
	WARN_ON(obj->dma_buf);
	dma_resv_fini(&obj->_resv);
}

int drm_gem_object_init(struct drm_device *dev, struct drm_gem_object *obj, size_t size)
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
	return 0;
}

/* Linux names the page offset of a node in vm_node; a core-backed object keeps the core's offset there instead of one from the offset manager. */
static void set_core_offset(struct drm_gem_object *obj, u64 offset, size_t size)
{
	obj->vma_node.vm_node.start = offset >> PAGE_SHIFT;
	obj->vma_node.vm_node.size = size >> PAGE_SHIFT;
}

int drm_gem_create_mmap_offset_size(struct drm_gem_object *obj, size_t size)
{
	struct drm_device *dev = obj->dev;
	struct lkpi_gem *core = lkpi_drm_gem_core(obj);
	u64 offset;
	int rc;

	if (!core) {
		if (!dev->vma_offset_manager)
			return -ENODEV;
		return drm_vma_offset_add(dev->vma_offset_manager, &obj->vma_node, size / PAGE_SIZE);
	}
	rc = lkpi_gem_mmap_offset(core, &offset);
	if (rc)
		return rc;
	set_core_offset(obj, offset, size);
	return 0;
}

int drm_gem_create_mmap_offset(struct drm_gem_object *obj)
{
	return drm_gem_create_mmap_offset_size(obj, obj->size);
}

void drm_gem_free_mmap_offset(struct drm_gem_object *obj)
{
	struct drm_device *dev = obj->dev;

	if (lkpi_drm_gem_core(obj))
		set_core_offset(obj, 0, 0);
	else if (dev->vma_offset_manager)
		drm_vma_offset_remove(dev->vma_offset_manager, &obj->vma_node);
}

void drm_gem_object_release(struct drm_gem_object *obj)
{
	drm_gem_private_object_fini(obj);
	drm_gem_free_mmap_offset(obj);
	unlink_core(obj);
}

void drm_gem_object_free(struct kref *kref)
{
	struct drm_gem_object *obj = container_of(kref, struct drm_gem_object, refcount);

	if (WARN_ON(!obj->funcs->free))
		return;
	obj->funcs->free(obj);
}

static void gem_handle_get(struct drm_gem_object *obj)
{
	WARN_ON(!mutex_is_locked(&obj->dev->object_name_lock));
	if (obj->handle_count++ == 0)
		drm_gem_object_get(obj);
}

void drm_gem_object_handle_put_unlocked(struct drm_gem_object *obj)
{
	struct drm_device *dev = obj->dev;
	bool final = false;

	if (WARN_ON(obj->handle_count == 0))
		return;
	mutex_lock(&dev->object_name_lock);
	/* Linux also drops an exported dma-buf here; this runtime never creates one (PRIME is not bridged), see drm_gem_private_object_fini(). */
	if (--obj->handle_count == 0)
		final = true;
	mutex_unlock(&dev->object_name_lock);
	if (final)
		drm_gem_object_put(obj);
}

bool drm_gem_object_handle_get_if_exists_unlocked(struct drm_gem_object *obj)
{
	struct drm_device *dev = obj->dev;

	mutex_lock(&dev->object_name_lock);
	/* Drivers build internal framebuffers on objects that never had a handle: the count can be zero. */
	if (!obj->handle_count) {
		mutex_unlock(&dev->object_name_lock);
		return false;
	}
	gem_handle_get(obj);
	mutex_unlock(&dev->object_name_lock);
	return true;
}

static void release_handle(struct drm_gem_object *obj, struct drm_file *file_priv)
{
	if (obj->funcs->close)
		obj->funcs->close(obj, file_priv);
	drm_vma_node_revoke(&obj->vma_node, file_priv);
	drm_gem_object_handle_put_unlocked(obj);
}

int drm_gem_handle_delete(struct drm_file *filp, u32 handle)
{
	struct drm_gem_object *obj;

	spin_lock(&filp->table_lock);
	/* Marks the slot taken but empty, so a second delete of the same handle fails while the release below runs. */
	obj = idr_replace(&filp->object_idr, NULL, handle);
	spin_unlock(&filp->table_lock);
	if (IS_ERR_OR_NULL(obj))
		return -EINVAL;
	release_handle(obj, filp);
	spin_lock(&filp->table_lock);
	idr_remove(&filp->object_idr, handle);
	spin_unlock(&filp->table_lock);
	return 0;
}

static int drm_gem_handle_create_tail(struct drm_file *file_priv, struct drm_gem_object *obj, u32 *handlep)
{
	struct drm_device *dev = obj->dev;
	int ret;

	WARN_ON(!mutex_is_locked(&dev->object_name_lock));
	gem_handle_get(obj);
	idr_preload(GFP_KERNEL);
	spin_lock(&file_priv->table_lock);
	/* The slot is filled with NULL first, so a lookup cannot see the object before open() has run. */
	ret = idr_alloc(&file_priv->object_idr, NULL, 1, 0, GFP_NOWAIT);
	spin_unlock(&file_priv->table_lock);
	idr_preload_end();
	mutex_unlock(&dev->object_name_lock);
	if (ret < 0)
		goto err_unref;
	*handlep = ret;
	ret = drm_vma_node_allow(&obj->vma_node, file_priv);
	if (ret)
		goto err_remove;
	if (obj->funcs->open) {
		ret = obj->funcs->open(obj, file_priv);
		if (ret)
			goto err_revoke;
	}
	spin_lock(&file_priv->table_lock);
	obj = idr_replace(&file_priv->object_idr, obj, *handlep);
	spin_unlock(&file_priv->table_lock);
	WARN_ON(obj != NULL);
	return 0;

err_revoke:
	drm_vma_node_revoke(&obj->vma_node, file_priv);
err_remove:
	spin_lock(&file_priv->table_lock);
	idr_remove(&file_priv->object_idr, *handlep);
	spin_unlock(&file_priv->table_lock);
err_unref:
	drm_gem_object_handle_put_unlocked(obj);
	return ret;
}

int drm_gem_handle_create(struct drm_file *file_priv, struct drm_gem_object *obj, u32 *handlep)
{
	mutex_lock(&obj->dev->object_name_lock);
	return drm_gem_handle_create_tail(file_priv, obj, handlep);
}

struct drm_gem_object *drm_gem_object_lookup(struct drm_file *filp, u32 handle)
{
	struct drm_gem_object *obj;

	spin_lock(&filp->table_lock);
	obj = idr_find(&filp->object_idr, handle);
	if (obj)
		drm_gem_object_get(obj);
	spin_unlock(&filp->table_lock);
	return obj;
}

int drm_gem_dumb_map_offset(struct drm_file *file, struct drm_device *dev, u32 handle, u64 *offset)
{
	struct drm_gem_object *obj = drm_gem_object_lookup(file, handle);
	int ret;

	if (!obj)
		return -ENOENT;
	/* Imported objects have no storage here to map. */
	if (drm_gem_is_imported(obj)) {
		ret = -EINVAL;
	} else {
		ret = drm_gem_create_mmap_offset(obj);
		if (!ret)
			*offset = drm_vma_node_offset_addr(&obj->vma_node);
	}
	drm_gem_object_put(obj);
	return ret;
}

void drm_gem_vm_open(struct vm_area_struct *vma)
{
	drm_gem_object_get(vma->vm_private_data);
}

void drm_gem_vm_close(struct vm_area_struct *vma)
{
	drm_gem_object_put(vma->vm_private_data);
}
