// SPDX-License-Identifier: GPL-2.0-only
// Object caches of the shared runtime on the shim heap.
#include "lkpi_common.h"
#include <linux/slab.h>

struct kmem_cache {
	size_t size;
	void (*ctor)(void *object);
	/* SLAB_TYPESAFE_BY_RCU: readers may still look at a freed object and rely on finding one of the same type. i915 does so
	 * with its requests. The memory stays with the cache, untouched, until the next object or the end of the cache. */
	bool keeps_freed;
	void *freed;
};

/* The link of a kept object lies behind it: inside it would overwrite what a late reader looks at. */
static void **link_behind(const struct kmem_cache *cache, void *object)
{
	return (void **)((char *)object + cache->size);
}

static void *take_freed(struct kmem_cache *cache)
{
	void *object = cache->freed;

	if (object)
		cache->freed = *link_behind(cache, object);
	return object;
}

struct kmem_cache *kmem_cache_create(const char *name, unsigned int size, unsigned int align, unsigned long flags,
				     void (*ctor)(void *))
{
	struct kmem_cache *cache = kzalloc(sizeof(*cache), GFP_KERNEL);

	(void)name;
	(void)align;
	if (!cache)
		return NULL;
	cache->size = ALIGN((size_t)size, sizeof(void *));
	cache->ctor = ctor;
	cache->keeps_freed = flags & SLAB_TYPESAFE_BY_RCU;
	return cache;
}

void kmem_cache_destroy(struct kmem_cache *cache)
{
	void *object;

	if (!cache)
		return;
	while ((object = take_freed(cache)))
		kfree(object);
	kfree(cache);
}

/* As in Linux the constructor runs once for the memory: an object that comes back is still constructed. */
void *kmem_cache_alloc(struct kmem_cache *cache, gfp_t flags)
{
	void *object = take_freed(cache);

	if (object)
		return object;
	object = kmalloc(cache->size + (cache->keeps_freed ? sizeof(void *) : 0), flags);
	if (object && cache->ctor)
		cache->ctor(object);
	return object;
}

void *kmem_cache_zalloc(struct kmem_cache *cache, gfp_t flags)
{
	void *object = kmem_cache_alloc(cache, flags);

	return object ? memset(object, 0, cache->size) : NULL;
}

void kmem_cache_free(struct kmem_cache *cache, void *object)
{
	if (!cache->keeps_freed || !object) {
		kfree(object);
		return;
	}
	*link_behind(cache, object) = cache->freed;
	cache->freed = object;
}
