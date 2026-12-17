// SPDX-License-Identifier: GPL-2.0-only
// The GEM API under its Linux names (shim/drmrt/gem.c) on the real drm_gem/drm_file/drm_device types, the unmodified Linux
// idr and drm_vma_manager underneath, and a fake generic core behind the gembridge. Expectations are the documented Linux
// contracts: handle numbering from 1, object refs held by handles, funcs->open/close/free calls, mmap offset allocation.
#include <linux/idr.h>
#include <linux/slab.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_vma_manager.h>
#include <osum/drmgem.h>
#include <osum/drmrt.h>
#include <osum/gembridge.h>
#include "drmtest.h"

#define CLIENT 7
#define OBJ_BYTES (4 * PAGE_SIZE)
#define CORE_OFFSET_BASE 0x40000000ULL
#define MANAGER_START 0x100000UL
#define MANAGER_PAGES 0x10000UL
#define FAKE_HANDLES 16

/* The fake core: handles are table slots, the "id" of a buffer is its slot number, offsets are derived from it. */
static struct {
	bool open[FAKE_HANDLES];
	u32 live, creates, closes;
	bool refuse_create;
} core;

static int fake_create(void *state, u32 client, u64 size, u32 placement, u32 *handle, u64 *id)
{
	u32 slot;

	(void)state;
	(void)placement;
	if (core.refuse_create || client != CLIENT)
		return -ENOMEM;
	for (slot = 1; slot < FAKE_HANDLES && core.open[slot]; slot++)
		;
	if (slot == FAKE_HANDLES || !size)
		return -ENOMEM;
	core.open[slot] = true;
	core.live++;
	core.creates++;
	*handle = slot;
	*id = slot;
	return 0;
}

static int fake_close(void *state, u32 client, u32 handle)
{
	(void)state;
	(void)client;
	if (handle >= FAKE_HANDLES || !core.open[handle])
		return -ENOENT;
	core.open[handle] = false;
	core.live--;
	core.closes++;
	return 0;
}

static int fake_offset(void *state, u32 client, u32 handle, u64 *offset)
{
	(void)state;
	(void)client;
	*offset = CORE_OFFSET_BASE + handle * OBJ_BYTES;
	return 0;
}

static int fake_prime_export(void *state, u32 client, u32 handle, int *fd)
{
	(void)state;
	(void)client;
	(void)handle;
	(void)fd;
	return -ENOSYS;
}

static int fake_prime_import(void *state, u32 client, int fd, u32 *handle, u64 *id, u64 *size)
{
	(void)state;
	(void)client;
	(void)fd;
	(void)handle;
	(void)id;
	(void)size;
	return -ENOSYS;
}

static const struct lkpi_gc_ops fake_ops = {
	.gem_create = fake_create, .gem_close = fake_close, .gem_mmap_offset = fake_offset,
	.prime_export = fake_prime_export, .prime_import = fake_prime_import,
};

/* A driver object: the Linux object embedded in the driver's own struct, as every driver does it. */
struct bo {
	struct drm_gem_object base;
	bool freed;
};

static int opens, closes, open_result;

static int bo_open(struct drm_gem_object *obj, struct drm_file *file)
{
	(void)obj;
	(void)file;
	opens++;
	return open_result;
}

static void bo_close(struct drm_gem_object *obj, struct drm_file *file)
{
	(void)obj;
	(void)file;
	closes++;
}

static void bo_free(struct drm_gem_object *obj)
{
	struct bo *bo = container_of(obj, struct bo, base);

	drm_gem_object_release(obj);
	bo->freed = true;
}

static const struct drm_gem_object_funcs bo_funcs = { .open = bo_open, .close = bo_close, .free = bo_free };

static struct drm_driver driver = { .driver_features = DRIVER_GEM };
static struct drm_device dev;
static struct drm_vma_offset_manager manager;
static struct drm_file file_a, file_b;
static struct lkpi_gem_dev gdev;
static struct bo bo1, bo2, bo3, priv;

static void init_file(struct drm_file *file)
{
	spin_lock_init(&file->table_lock);
	idr_init_base(&file->object_idr, 1);
	file->minor = NULL;
}

static void setup(void)
{
	lkpi_xarray_init();
	mutex_init(&dev.object_name_lock);
	dev.driver = &driver;
	dev.vma_offset_manager = &manager;
	drm_vma_offset_manager_init(&manager, MANAGER_START, MANAGER_PAGES);
	init_file(&file_a);
	init_file(&file_b);
	lkpi_gem_dev_init(&gdev, &fake_ops, NULL);
	bo1.base.funcs = bo2.base.funcs = bo3.base.funcs = priv.base.funcs = &bo_funcs;
}

static void test_init_and_release(void)
{
	drmtest_check(drm_gem_object_init(&dev, &bo1.base, OBJ_BYTES) == -ENODEV, "gem: object_init without a bound core is refused");
	drmtest_check(lkpi_drm_gem_bind(&gdev, CLIENT) == 0, "gem: bind the core");
	drmtest_check(lkpi_drm_gem_bind(&gdev, CLIENT) == -EBUSY, "gem: a second binding is refused");
	drmtest_check(drm_gem_object_init(&dev, &bo1.base, OBJ_BYTES) == 0, "gem: object_init makes an object");
	drmtest_check(core.live == 1 && lkpi_drm_gem_core(&bo1.base), "gem: object_init made exactly one core buffer, linked to the object");
	drmtest_check(bo1.base.dev == &dev && bo1.base.size == OBJ_BYTES && !bo1.base.filp, "gem: dev and size are set, no shmem file");
	drmtest_check(kref_read(&bo1.base.refcount) == 1 && bo1.base.handle_count == 0, "gem: one reference, no handle");
	drmtest_check(bo1.base.resv == &bo1.base._resv, "gem: the object has its own reservation object");
	drmtest_check(!drm_vma_node_start(&bo1.base.vma_node), "gem: no mmap offset yet");
	drmtest_check(drm_gem_object_init(&dev, &bo2.base, 0) == -EINVAL && core.live == 1, "gem: a zero size is refused and leaves no core buffer");
	core.refuse_create = true;
	drmtest_check(drm_gem_object_init(&dev, &bo2.base, OBJ_BYTES) == -ENOMEM && core.live == 1, "gem: a core refusal is passed on");
	drmtest_check(!lkpi_drm_gem_core(&bo2.base), "gem: a refused object has no core link");
	core.refuse_create = false;
}

static void test_mmap_offset(void)
{
	u64 offset;

	drmtest_check(drm_gem_create_mmap_offset(&bo1.base) == 0, "gem: create_mmap_offset on a core object");
	offset = drm_vma_node_offset_addr(&bo1.base.vma_node);
	drmtest_check(offset == CORE_OFFSET_BASE + 1 * OBJ_BYTES, "gem: the offset is the core's offset of the buffer");
	drmtest_check(drm_vma_node_start(&bo1.base.vma_node), "gem: the node counts as allocated");
	drmtest_check(drm_gem_create_mmap_offset(&bo1.base) == 0 && drm_vma_node_offset_addr(&bo1.base.vma_node) == offset,
		      "gem: a second create keeps the same offset");
	drm_gem_free_mmap_offset(&bo1.base);
	drmtest_check(!drm_vma_node_start(&bo1.base.vma_node), "gem: free_mmap_offset clears the node");

	drm_gem_private_object_init(&dev, &priv.base, OBJ_BYTES);
	drmtest_check(core.live == 1 && !lkpi_drm_gem_core(&priv.base), "gem: a private object has no core buffer");
	drmtest_check(drm_gem_create_mmap_offset(&priv.base) == 0 && drm_vma_node_start(&priv.base.vma_node),
		      "gem: a private object takes its offset from the offset manager");
	drmtest_check(drm_vma_node_offset_addr(&priv.base.vma_node) >= (u64)MANAGER_START << PAGE_SHIFT,
		      "gem: that offset lies in the manager's range");
	drm_gem_free_mmap_offset(&priv.base);
	drmtest_check(!drm_vma_node_start(&priv.base.vma_node), "gem: free_mmap_offset returns the manager's range");
	drm_gem_object_release(&priv.base);
	drmtest_check(core.live == 1, "gem: releasing a private object touches no core buffer");
}

static void test_handles(void)
{
	struct drm_gem_object *found;
	u32 h1, h2, hb;
	u64 offset;

	drmtest_check(!drm_gem_object_handle_get_if_exists_unlocked(&bo1.base) && bo1.base.handle_count == 0,
		      "gem: an object without handle takes no handle reference");
	drmtest_check(drm_gem_handle_create(&file_a, &bo1.base, &h1) == 0 && h1 == 1, "gem: the first handle of a file is 1");
	drmtest_check(bo1.base.handle_count == 1 && kref_read(&bo1.base.refcount) == 2, "gem: a handle holds one object reference");
	drmtest_check(opens == 1, "gem: funcs->open ran once");
	drmtest_check(drm_gem_object_init(&dev, &bo2.base, OBJ_BYTES) == 0 && drm_gem_handle_create(&file_a, &bo2.base, &h2) == 0 && h2 == 2,
		      "gem: the next handle of the same file is 2");
	drmtest_check(drm_gem_handle_create(&file_b, &bo1.base, &hb) == 0 && hb == 1, "gem: handle numbers are per file");
	drmtest_check(bo1.base.handle_count == 2 && kref_read(&bo1.base.refcount) == 2, "gem: two handles on one object take one reference together");

	found = drm_gem_object_lookup(&file_a, h1);
	drmtest_check(found == &bo1.base && kref_read(&bo1.base.refcount) == 3, "gem: lookup returns the object with a new reference");
	drm_gem_object_put(found);
	drmtest_check(!drm_gem_object_lookup(&file_a, 99) && !drm_gem_object_lookup(&file_a, 0), "gem: lookup of an unknown handle is NULL");
	drmtest_check(kref_read(&bo1.base.refcount) == 2, "gem: a failed lookup takes no reference");

	open_result = -EPERM;
	drmtest_check(drm_gem_object_init(&dev, &bo3.base, OBJ_BYTES) == 0 && drm_gem_handle_create(&file_a, &bo3.base, &h2) == -EPERM,
		      "gem: a failing funcs->open fails the handle creation");
	drmtest_check(bo3.base.handle_count == 0 && kref_read(&bo3.base.refcount) == 1, "gem: the failed handle left no reference behind");
	open_result = 0;
	drmtest_check(drm_gem_handle_create(&file_a, &bo3.base, &h2) == 0 && h2 == 3, "gem: the failed handle number was given back");

	drmtest_check(drm_gem_object_handle_get_if_exists_unlocked(&bo1.base) && bo1.base.handle_count == 3, "gem: an object with handles takes one more");
	drm_gem_object_handle_put_unlocked(&bo1.base);
	drmtest_check(bo1.base.handle_count == 2, "gem: and gives it back");
	drmtest_check(drm_gem_dumb_map_offset(&file_a, &dev, h2, &offset) == 0 &&
		      offset == CORE_OFFSET_BASE + lkpi_drm_gem_core(&bo3.base)->handle * OBJ_BYTES, "gem: dumb_map_offset returns the core's offset");
	drmtest_check(drm_gem_dumb_map_offset(&file_a, &dev, 99, &offset) == -ENOENT, "gem: dumb_map_offset of an unknown handle is -ENOENT");
	drmtest_check(kref_read(&bo3.base.refcount) == 2, "gem: dumb_map_offset leaves no reference behind");
	drmtest_check(drm_gem_handle_delete(&file_a, h1) == 0 && closes == 1, "gem: delete runs funcs->close");
	drmtest_check(!drm_gem_object_lookup(&file_a, h1) && drm_gem_handle_delete(&file_a, h1) == -EINVAL, "gem: a deleted handle is gone for good");
	drmtest_check(drm_gem_handle_delete(&file_a, 77) == -EINVAL, "gem: delete of an unknown handle fails");
	drmtest_check(bo1.base.handle_count == 1 && !bo1.freed, "gem: the object lives on while another file holds a handle");
}

static void test_teardown(void)
{
	drm_gem_handle_delete(&file_b, 1);
	drm_gem_handle_delete(&file_a, 2);
	drm_gem_handle_delete(&file_a, 3);
	drmtest_check(!bo2.freed && kref_read(&bo2.base.refcount) == 1, "gem: the creator's reference keeps the object after its last handle went");
	drm_gem_object_put(&bo1.base);
	drm_gem_object_put(&bo2.base);
	drm_gem_object_put(&bo3.base);
	drmtest_check(bo1.freed && bo2.freed && bo3.freed, "gem: the last put calls funcs->free");
	drmtest_check(core.live == 0 && core.closes == core.creates, "gem: every core buffer was closed again");
	drmtest_check(lkpi_drm_gem_unbind() == 0, "gem: no object leaked");

	lkpi_drm_gem_bind(&gdev, CLIENT);
	drm_gem_object_init(&dev, &bo1.base, OBJ_BYTES);
	drmtest_check(lkpi_drm_gem_unbind() == 1, "gem: unbind reports an object that was never released");
	drm_gem_object_release(&bo1.base);
}

/* A Linux contract broken inside the runtime shows as a WARN; naming the phase tells where. */
static void expect_quiet(const char *phase)
{
	drmtest_check(drmtest_take_warnings() == 0, phase);
}

void test_gem(void)
{
	setup();
	test_init_and_release();
	expect_quiet("gem: no WARN while creating and releasing objects");
	test_mmap_offset();
	expect_quiet("gem: no WARN while allocating mmap offsets");
	test_handles();
	expect_quiet("gem: no WARN while creating, looking up and deleting handles");
	test_teardown();
	expect_quiet("gem: no WARN while tearing down");
}
