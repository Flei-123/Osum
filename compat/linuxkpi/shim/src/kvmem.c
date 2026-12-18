// SPDX-License-Identifier: GPL-2.0-only
// kv*, vmalloc and duplication helpers of the shared runtime on the shim heap (the one implementation for the Wi-Fi
// module set, the DRM modules and the drmlib host tests). There is no vmalloc area behind the heap, so the kv* and
// vmalloc families are the plain heap and kvfree()/vfree() are kfree().
#include <linux/slab.h>
#include <linux/mm.h>
#include <linux/vmalloc.h>

void *kvmalloc(size_t size, gfp_t flags)
{
	return kmalloc(size, flags);
}

void *kvzalloc(size_t size, gfp_t flags)
{
	return kzalloc(size, flags);
}

void kvfree(const void *ptr)
{
	kfree(ptr);
}

void *kvrealloc(const void *p, size_t size, gfp_t flags)
{
	return krealloc((void *)p, size, flags);
}

void *kmemdup(const void *src, size_t len, gfp_t flags)
{
	void *copy = kmalloc(len, flags);

	if (copy)
		__builtin_memcpy(copy, src, len);
	return copy;
}

void *kvmemdup(const void *src, size_t len, gfp_t flags)
{
	return kmemdup(src, len, flags);
}

/* Counts by hand: this file also links into the drmlib host tests, which have no string runtime (no strlen). */
char *kstrdup(const char *s, gfp_t gfp)
{
	size_t len = 0;

	if (!s)
		return NULL;
	while (s[len])
		len++;
	return kmemdup(s, len + 1, gfp);
}

/* Linux hands back .rodata strings unchanged and frees only heap ones; the shim cannot tell them apart, so it always copies and kfree_const always frees. */
const char *kstrdup_const(const char *s, gfp_t gfp)
{
	return kstrdup(s, gfp);
}

void kfree_const(const void *x)
{
	kfree(x);
}

void *vmalloc(unsigned long size)
{
	return kmalloc(size, GFP_KERNEL);
}

void *vzalloc(unsigned long size)
{
	return kzalloc(size, GFP_KERNEL);
}

void vfree(const void *addr)
{
	kfree(addr);
}
