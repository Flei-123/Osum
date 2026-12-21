// SPDX-License-Identifier: GPL-2.0-only
// DRM syncobj runtime (drm_syncobj.c equivalent): binary and timeline dma_fence containers in file->syncobj_idr.
#include <linux/fs.h>
#include <drm/drm_file.h>
#include <drm/drm_syncobj.h>
#include <linux/dma-fence-chain.h>
#include <linux/idr.h>
#include <linux/slab.h>

int drm_syncobj_create(struct drm_syncobj **out_syncobj, uint32_t flags, struct dma_fence *fence)
{
	struct drm_syncobj *syncobj;

	if (!out_syncobj)
		return -EINVAL;
	syncobj = kzalloc(sizeof(*syncobj), GFP_KERNEL);
	if (!syncobj)
		return -ENOMEM;
	kref_init(&syncobj->refcount);
	INIT_LIST_HEAD(&syncobj->cb_list);
	INIT_LIST_HEAD(&syncobj->ev_fd_list);
	spin_lock_init(&syncobj->lock);
	if (flags & DRM_SYNCOBJ_CREATE_SIGNALED)
		drm_syncobj_replace_fence(syncobj, dma_fence_get_stub());
	else if (fence)
		drm_syncobj_replace_fence(syncobj, fence);
	*out_syncobj = syncobj;
	return 0;
}

void drm_syncobj_free(struct kref *kref)
{
	struct drm_syncobj *syncobj = container_of(kref, struct drm_syncobj, refcount);

	drm_syncobj_replace_fence(syncobj, NULL);
	kfree(syncobj);
}

struct drm_syncobj *drm_syncobj_find(struct drm_file *file_private, u32 handle)
{
	struct drm_syncobj *syncobj;

	if (!file_private)
		return NULL;
	syncobj = idr_find(&file_private->syncobj_idr, (int)handle);
	if (syncobj)
		drm_syncobj_get(syncobj);
	return syncobj;
}

void drm_syncobj_replace_fence(struct drm_syncobj *syncobj, struct dma_fence *fence)
{
	struct dma_fence *old;

	if (!syncobj)
		return;
	if (fence)
		dma_fence_get(fence);
	old = rcu_dereference_protected(syncobj->fence, 1);
	rcu_assign_pointer(syncobj->fence, fence);
	if (old)
		dma_fence_put(old);
}

void drm_syncobj_add_point(struct drm_syncobj *syncobj, struct dma_fence_chain *chain,
			   struct dma_fence *fence, uint64_t point)
{
	struct dma_fence *prev;

	if (!syncobj || !chain || !fence)
		return;
	prev = drm_syncobj_fence_get(syncobj);
	dma_fence_chain_init(chain, prev, fence, point);
	drm_syncobj_replace_fence(syncobj, &chain->base);
	if (prev)
		dma_fence_put(prev);
}
