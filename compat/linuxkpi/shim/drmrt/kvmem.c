// SPDX-License-Identifier: GPL-2.0-only
// Memory helpers of the DRM libraries on the shim heap. There is no vmalloc area behind the heap, so the kv* family is
// the plain heap and kvfree() is kfree().
#include <linux/slab.h>
#include <linux/mm.h>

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
