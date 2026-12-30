// SPDX-License-Identifier: GPL-2.0-only
// Object caches on the real heap: what a reader may still see of an object that was freed.
#include <linux/slab.h>
#include "rt_check.h"

#define ODD_BYTES 77
#define OBJECTS 500

static unsigned int constructed;

static void construct(void *object)
{
	constructed++;
	memset(object, 0x11, ODD_BYTES);
}

static bool still_holds(const unsigned char *object, unsigned char value)
{
	unsigned int i;

	for (i = 0; i < ODD_BYTES; i++)
		if (object[i] != value)
			return false;
	return true;
}

/* i915 looks at requests that were freed: they have to stay what they were. */
static void freed_objects_stay_readable(void)
{
	struct kmem_cache *cache = kmem_cache_create("typesafe", ODD_BYTES, 8, SLAB_TYPESAFE_BY_RCU, construct);
	unsigned char *object[OBJECTS];
	size_t used = lkpi_heap_used();
	bool intact = true, again = true;
	unsigned int i;

	constructed = 0;
	for (i = 0; i < OBJECTS; i++)
		object[i] = memset(kmem_cache_alloc(cache, 0), (int)(i & 0xff), ODD_BYTES);
	for (i = 0; i < OBJECTS; i++)
		kmem_cache_free(cache, object[i]);
	kfree(kzalloc(ODD_BYTES, 0));
	for (i = 0; i < OBJECTS; i++)
		intact = intact && still_holds(object[i], i & 0xff);
	check(intact, "a freed object of a type-safe cache keeps its contents");
	for (i = OBJECTS; i-- > 0;)
		again = again && kmem_cache_alloc(cache, 0) == object[i];
	check(again && constructed == OBJECTS, "the next objects are the freed ones, constructed once");
	for (i = 0; i < OBJECTS; i++)
		kmem_cache_free(cache, object[i]);
	kmem_cache_destroy(cache);
	check(lkpi_heap_used() < used, "the end of the cache gives its objects back");
}

static void plain_objects_go_back(void)
{
	struct kmem_cache *cache = kmem_cache_create("plain", ODD_BYTES, 8, 0, construct);
	size_t used = lkpi_heap_used();
	unsigned char *object = kmem_cache_alloc(cache, 0);

	check(still_holds(object, 0x11), "an object is constructed");
	kmem_cache_free(cache, object);
	check(lkpi_heap_used() == used, "a freed object of a plain cache is free memory");
	object = kmem_cache_zalloc(cache, 0);
	check(still_holds(object, 0), "an object that is asked for empty is empty");
	kmem_cache_free(cache, object);
	kmem_cache_destroy(cache);
}

void object_caches(void)
{
	freed_objects_stay_readable();
	plain_objects_go_back();
}
