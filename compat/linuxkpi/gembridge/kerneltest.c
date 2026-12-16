// SPDX-License-Identifier: GPL-2.0-only
// Host test of the kernel-ABI adapter (shim/src/drm_gc_kernel.c): the bridge reaches the generic core through k_gc_* words.
// The fake kernel below follows kernel/gfx/drm/gpucore/gcbridge.fi: positive errno, 64-bit outputs written through pointers.
#include <osum/gembridge.h>
#include <osum/osum_if.h>
#include "../hosttest/hostrt.h"

#define CORE_COOKIE 0x1234ULL
#define CLIENT 7
#define HANDLE 5ULL
#define MMAP_OFFSET 0x500000ULL
#define VENDOR_ID 0x4F53ULL
#define BACKEND_TAG 0xBEEFULL

static struct {
	u64 core, client, size, placement, close_client, close_handle, mmap_handle, unreg_tag;
	int creates, closes, registers, unregisters;
	u64 fail_create, accept_register;
	struct osum_gc_backend seen;
} kernel;

u64 k_gc_gem_create(u64 core, u64 client, u64 size, u64 placement, u64 *handle, u64 *id)
{
	kernel.core = core;
	kernel.client = client;
	kernel.size = size;
	kernel.placement = placement;
	kernel.creates++;
	if (kernel.fail_create)
		return kernel.fail_create;
	*handle = HANDLE;
	*id = HANDLE + 1;
	return 0;
}

u64 k_gc_gem_close(u64 core, u64 client, u64 handle)
{
	(void)core;
	kernel.close_client = client;
	kernel.close_handle = handle;
	kernel.closes++;
	return 0;
}

u64 k_gc_gem_mmap_offset(u64 client, u64 handle, u64 *offset)
{
	(void)client;
	kernel.mmap_handle = handle;
	*offset = MMAP_OFFSET;
	return 0;
}

u64 k_gc_register(const struct osum_gc_backend *backend)
{
	kernel.seen = *backend;
	kernel.registers++;
	return kernel.accept_register;
}

void k_gc_unregister(u64 tag)
{
	kernel.unreg_tag = tag;
	kernel.unregisters++;
}

int harness_main(void)
{
	struct lkpi_gem_dev dev;
	struct lkpi_gem *obj = NULL;
	struct osum_gc_backend backend = { .run = 0x1000, .reset = 0x2000, .vendor = VENDOR_ID, .device = 1, .va_bits = 40, .engines = 3, .tag = BACKEND_TAG };
	u64 offset = 0;
	int fd = -1, rc;

	lkpi_gem_dev_init(&dev, &lkpi_gc_kernel_ops, (void *)CORE_COOKIE);
	rc = lkpi_gem_create(&dev, CLIENT, 8192, LKPI_GEM_PLACE_SYSTEM, &obj);
	check(rc == 0 && obj, "kernel: ", "create reaches the core and returns an object");
	check(kernel.core == CORE_COOKIE && kernel.client == CLIENT && kernel.size == 8192 && kernel.placement == LKPI_GEM_PLACE_SYSTEM,
	      "kernel: ", "the core sees the cookie, client, size and placement unchanged");
	check(obj && obj->handle == HANDLE && obj->id == HANDLE + 1, "kernel: ", "the 64-bit outputs become the handle and the identity");
	check(obj && lkpi_gem_mmap_offset(obj, &offset) == 0 && offset == MMAP_OFFSET && kernel.mmap_handle == HANDLE,
	      "kernel: ", "the mmap offset of the right handle comes back");
	check(obj && lkpi_gem_prime_export(obj, &fd) == -ENOSYS, "kernel: ", "PRIME export is refused until the kernel side exports it");
	lkpi_gem_put(obj);
	check(kernel.closes == 1 && kernel.close_client == CLIENT && kernel.close_handle == HANDLE, "kernel: ", "the last put closes the core handle once");

	kernel.fail_create = ENOMEM;
	rc = lkpi_gem_create(&dev, CLIENT, 4096, LKPI_GEM_PLACE_VRAM, &obj);
	check(rc == -ENOMEM && dev.live == 0, "kernel: ", "a positive kernel errno becomes a negative one and leaks no object");
	kernel.fail_create = 0;
	check(lkpi_gem_dev_exit(&dev) == 0, "kernel: ", "no object outlives the device");

	kernel.accept_register = 1;
	check(lkpi_gc_backend_register(&backend) == 0 && kernel.seen.vendor == VENDOR_ID && kernel.seen.tag == BACKEND_TAG && kernel.seen.run == 0x1000,
	      "kernel: ", "the backend table reaches the kernel as given");
	kernel.accept_register = 0;
	check(lkpi_gc_backend_register(&backend) == -EBUSY, "kernel: ", "a refused registration is reported as busy");
	lkpi_gc_backend_unregister(BACKEND_TAG);
	check(kernel.unregisters == 1 && kernel.unreg_tag == BACKEND_TAG, "kernel: ", "unregister passes the tag");

	out("kernel: result pass=");
	out_num(passed);
	out(" fail=");
	out_num(failed);
	out("\n");
	return failed ? 1 : 0;
}
