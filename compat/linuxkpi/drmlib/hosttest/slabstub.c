// SPDX-License-Identifier: GPL-2.0-only
// kmem_cache of the host tests: a recycling free list on the bump arena (the arena never gives memory back and the
// libraries under test churn through nodes and blocks). Objects always come back zeroed, like slab objects of the
// kernel caches the libraries create (their constructors zero them).
#include <linux/slab.h>
#include <linux/string.h>
#include "drmtest.h"

#define CACHES_MAX 4

struct kmem_cache {
	unsigned int size;
	void *free_list;
};

static struct kmem_cache caches[CACHES_MAX];
static int cache_count;
static long objects_live;

struct kmem_cache *kmem_cache_create(const char *name, unsigned int size, unsigned int align, unsigned long flags,
				     void (*ctor)(void *))
{
	(void)name;
	(void)align;
	(void)flags;
	(void)ctor;
	if (cache_count == CACHES_MAX)
		return NULL;
	caches[cache_count].size = size < sizeof(void *) ? sizeof(void *) : size;
	return &caches[cache_count++];
}

void *kmem_cache_zalloc(struct kmem_cache *cache, gfp_t flags)
{
	void **object = cache->free_list;

	if (object) {
		cache->free_list = *object;
		memset(object, 0, cache->size);
	} else {
		object = kzalloc(cache->size, flags);
	}
	if (object)
		objects_live++;
	return object;
}

void *kmem_cache_alloc(struct kmem_cache *cache, gfp_t flags)
{
	return kmem_cache_zalloc(cache, flags);
}

void kmem_cache_free(struct kmem_cache *cache, void *object)
{
	*(void **)object = cache->free_list;
	cache->free_list = object;
	objects_live--;
}

void kmem_cache_destroy(struct kmem_cache *cache)
{
	(void)cache;
}

long drmtest_slab_live(void)
{
	return objects_live;
}
