/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SLAB_H
#define LKPI_LINUX_SLAB_H
#include <linux/kernel.h>
#define SLAB_HWCACHE_ALIGN 0x2000U
#define SLAB_ACCOUNT 0U
struct kmem_cache;
#define ARCH_DMA_MINALIGN __alignof__(unsigned long long)
#define ARCH_KMALLOC_MINALIGN ARCH_DMA_MINALIGN
#define KMEM_CACHE(__struct, __flags) kmem_cache_create(#__struct, sizeof(struct __struct), __alignof__(struct __struct), (__flags), NULL)
struct kmem_cache *kmem_cache_create(const char *name, unsigned int size, unsigned int align, unsigned long flags, void (*ctor)(void *));
void kmem_cache_destroy(struct kmem_cache *cache);
void *kmem_cache_alloc(struct kmem_cache *cache, gfp_t flags);
void *kmem_cache_zalloc(struct kmem_cache *cache, gfp_t flags);
void kmem_cache_free(struct kmem_cache *cache, void *obj);
#define kmalloc_array(n, size, flags) kcalloc((n), (size), (flags))
/* The caller-tracking variants only feed allocation statistics (CONFIG_SLUB_DEBUG): the allocation is a plain kmalloc. */
#define kmalloc_track_caller(size, flags) kmalloc(size, flags)
#define kmalloc_node_track_caller(size, flags, node) kmalloc(size, flags)
#define kzalloc_obj(p, flags) kzalloc(sizeof(*(p)), (flags))
void *kmemdup(const void *src, size_t len, gfp_t flags);
static inline void *kmemdup_array(const void *src, size_t count, size_t element_size, gfp_t flags)
{
	return kmemdup(src, array_size(count, element_size), flags);
}
char *kstrdup(const char *s, gfp_t gfp);
const char *kstrdup_const(const char *s, gfp_t gfp);
void kfree_const(const void *x);
void *kvmemdup(const void *src, size_t len, gfp_t flags);
#define kfree_sensitive(p) kfree(p)
#ifndef ZERO_SIZE_PTR
#define ZERO_SIZE_PTR ((void *)16)
#endif
#ifndef ZERO_OR_NULL_PTR
#define ZERO_OR_NULL_PTR(x) ((unsigned long)(x) <= (unsigned long)ZERO_SIZE_PTR)
#endif
#ifndef SLAB_TYPESAFE_BY_RCU
#define SLAB_TYPESAFE_BY_RCU 0x00080000U
#endif
#ifndef SLAB_PANIC
#define SLAB_PANIC 0x00040000U
#endif
#ifndef SLAB_RECLAIM_ACCOUNT
#define SLAB_RECLAIM_ACCOUNT 0x00020000U
#endif
/* The shim heap has no size classes and no LRU: a bucket is exactly the request, an LRU allocation a plain one. */
#define kmem_cache_alloc_lru(cache, lru, flags) kmem_cache_alloc((cache), (flags))
static inline size_t kmalloc_size_roundup(size_t size) { return size; }
void *kvrealloc(const void *p, size_t size, gfp_t flags);
static inline void *krealloc_array(void *p, size_t new_n, size_t new_size, gfp_t flags)
{
	size_t bytes;

	if (__builtin_mul_overflow(new_n, new_size, &bytes))
		return NULL;
	return krealloc(p, bytes, flags);
}
#endif
