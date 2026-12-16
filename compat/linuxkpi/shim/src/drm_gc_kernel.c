#include "lkpi.h"
#include <osum/gembridge.h>

/*
 * The kernel's generic GPU core as lkpi_gc_ops (module ABI k_gc_*, kernel/gfx/drm/gpucore/gcbridge.fi). The kernel
 * returns a positive errno and 64-bit outputs; the bridge wants negative errnos and u32 handles.
 */
static int to_errno(u64 rc)
{
	return rc ? -(int)rc : 0;
}

static int gem_create(void *core, u32 client, u64 size, u32 placement, u32 *handle, u64 *id)
{
	u64 handle_word = 0;
	int rc = to_errno(k_gc_gem_create((u64)core, client, size, placement, &handle_word, id));

	if (!rc)
		*handle = (u32)handle_word;
	return rc;
}

static int gem_close(void *core, u32 client, u32 handle)
{
	return to_errno(k_gc_gem_close((u64)core, client, handle));
}

static int gem_mmap_offset(void *core, u32 client, u32 handle, u64 *offset)
{
	(void)core;
	return to_errno(k_gc_gem_mmap_offset(client, handle, offset));
}

/* PRIME needs a file descriptor table entry of the calling client; the kernel side does not export it yet. */
static int prime_export(void *core, u32 client, u32 handle, int *fd)
{
	(void)core;
	(void)client;
	(void)handle;
	(void)fd;
	return -ENOSYS;
}

static int prime_import(void *core, u32 client, int fd, u32 *handle, u64 *id, u64 *size)
{
	(void)core;
	(void)client;
	(void)fd;
	(void)handle;
	(void)id;
	(void)size;
	return -ENOSYS;
}

const struct lkpi_gc_ops lkpi_gc_kernel_ops = {
	.gem_create = gem_create,
	.gem_close = gem_close,
	.gem_mmap_offset = gem_mmap_offset,
	.prime_export = prime_export,
	.prime_import = prime_import,
};

int lkpi_gc_backend_register(const struct osum_gc_backend *backend)
{
	return k_gc_register(backend) ? 0 : -EBUSY;
}

void lkpi_gc_backend_unregister(u64 tag)
{
	k_gc_unregister(tag);
}
