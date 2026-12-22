// SPDX-License-Identifier: GPL-2.0-only
// Host test of the GEM bridge against a fake generic core (no QEMU): handle lifetime, mmap offsets, leaks.
#include <osum/gembridge.h>
#include "../hosttest/hostrt.h"

#define MAX_HANDLES 32
#define MAX_BOS 16
#define PAGE_BYTES 4096ULL
#define BO_ID_BASE 1000ULL
#define MMAP_BASE 0x100000ULL
#define MMAP_STRIDE 0x10000ULL

/* ---- fake generic core: per-client handle table over a few buffer objects ---- */
struct fake_handle {
	bool used;
	u32 client;
	int bo;
};

struct fake_bo {
	u64 size;
};

static struct {
	struct fake_handle handles[MAX_HANDLES];
	struct fake_bo bos[MAX_BOS];
	int nbos;
	int creates;
	int closes;
	int bad_closes;
	bool fail_create;
} core;

static int new_handle(u32 client, int bo, u32 *handle)
{
	int i;

	for (i = 0; i < MAX_HANDLES; i++) {
		if (!core.handles[i].used) {
			core.handles[i] = (struct fake_handle){ true, client, bo };
			*handle = i + 1;
			return 0;
		}
	}
	return -ENOMEM;
}

static int fake_create(void *c, u32 client, u64 size, u32 placement, u32 *handle, u64 *id)
{
	(void)c;
	(void)placement;
	if (core.fail_create || core.nbos == MAX_BOS)
		return -ENOMEM;
	core.creates++;
	core.bos[core.nbos].size = (size + PAGE_BYTES - 1) & ~(PAGE_BYTES - 1);
	*id = BO_ID_BASE + core.nbos;
	if (new_handle(client, core.nbos, handle))
		return -ENOMEM;
	core.nbos++;
	return 0;
}

static int fake_close(void *c, u32 client, u32 handle)
{
	(void)c;
	if (!handle || handle > MAX_HANDLES || !core.handles[handle - 1].used || core.handles[handle - 1].client != client) {
		core.bad_closes++;
		return -ENOENT;
	}
	core.handles[handle - 1].used = false;
	core.closes++;
	return 0;
}

static int fake_mmap(void *c, u32 client, u32 handle, u64 *offset)
{
	(void)c;
	if (!handle || handle > MAX_HANDLES || !core.handles[handle - 1].used || core.handles[handle - 1].client != client)
		return -ENOENT;
	*offset = MMAP_BASE + handle * MMAP_STRIDE;
	return 0;
}

static const struct lkpi_gc_ops fake_ops = {
	fake_create, fake_close, fake_mmap,
};

static int open_handles(void)
{
	int i, n = 0;

	for (i = 0; i < MAX_HANDLES; i++)
		n += core.handles[i].used;
	return n;
}

/* ---- checks ---- */
#define gb_check(cond, name) check(cond, "gembridge: ", name)

static void reset_core(struct lkpi_gem_dev *dev)
{
	memset(&core, 0, sizeof(core));
	lkpi_gem_dev_init(dev, &fake_ops, &core);
}

static void test_init_and_create(struct lkpi_gem_dev *dev)
{
	struct lkpi_gc_ops partial = fake_ops;
	struct lkpi_gem *obj = NULL;
	struct lkpi_gem_dev other;

	partial.gem_mmap_offset = NULL;
	gb_check(lkpi_gem_dev_init(&other, &partial, &core) == -EINVAL, "init refuses an incomplete ops table");
	gb_check(lkpi_gem_create(dev, 1, 0, LKPI_GEM_PLACE_SYSTEM, &obj) == -EINVAL, "create refuses size 0");
	gb_check(lkpi_gem_create(dev, 1, 4096, 0, &obj) == -EINVAL, "create refuses no placement");
	gb_check(lkpi_gem_create(dev, 1, 4096, 0x80, &obj) == -EINVAL, "create refuses an unknown placement bit");
	gb_check(core.creates == 0 && dev->live == 0, "refused creates never reach the core");
	gb_check(lkpi_gem_create(dev, 1, 5000, LKPI_GEM_PLACE_VRAM, &obj) == 0 && obj && obj->handle && obj->size == 5000 &&
	      obj->placement == LKPI_GEM_PLACE_VRAM && dev->live == 1 && open_handles() == 1, "create makes one core handle");
	core.fail_create = true;
	gb_check(lkpi_gem_create(dev, 1, 4096, LKPI_GEM_PLACE_SYSTEM, &obj) == -ENOMEM && dev->live == 1 && allocs_live == 1,
	      "core failure is returned and leaves no half object");
	core.fail_create = false;
	lkpi_gem_put(obj);
}

static void test_refcount_and_mmap(struct lkpi_gem_dev *dev)
{
	struct lkpi_gem *obj = NULL;
	u64 off = 0;

	reset_core(dev);
	lkpi_gem_create(dev, 2, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	gb_check(lkpi_gem_mmap_offset(obj, &off) == 0 && off == MMAP_BASE + obj->handle * MMAP_STRIDE, "mmap offset comes from the core");
	lkpi_gem_get(obj);
	lkpi_gem_put(obj);
	gb_check(core.closes == 0 && dev->live == 1, "a put with another reference left keeps the core handle");
	lkpi_gem_put(obj);
	gb_check(core.closes == 1 && dev->live == 0 && open_handles() == 0 && core.bad_closes == 0, "the last put closes the core handle exactly once");
}

static void test_exit(struct lkpi_gem_dev *dev)
{
	struct lkpi_gem *obj = NULL;

	reset_core(dev);
	lkpi_gem_create(dev, 5, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	gb_check(lkpi_gem_dev_exit(dev) == 1, "exit reports a leaked object");
	reset_core(dev);
	lkpi_gem_create(dev, 5, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	lkpi_gem_put(obj);
	gb_check(lkpi_gem_dev_exit(dev) == 0, "exit after all puts reports no leak");
}

int harness_main(void)
{
	struct lkpi_gem_dev dev;

	reset_core(&dev);
	test_init_and_create(&dev);
	test_refcount_and_mmap(&dev);
	test_exit(&dev);
	out("gembridge: result pass=");
	out_num(passed);
	out(" fail=");
	out_num(failed);
	out("\n");
	return failed ? 1 : 0;
}
