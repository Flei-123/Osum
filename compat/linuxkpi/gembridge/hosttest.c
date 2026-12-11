// SPDX-License-Identifier: GPL-2.0-only
// Host test of the GEM bridge against a fake generic core (no QEMU): handle lifetime, PRIME export/import identity, leaks.
#include <linux/kernel.h>
#include <osum/gembridge.h>

#define MAX_HANDLES 32
#define MAX_BOS 16
#define PAGE_BYTES 4096ULL
#define FD_BASE 100
#define BO_ID_BASE 1000ULL
#define MMAP_BASE 0x100000ULL
#define MMAP_STRIDE 0x10000ULL
#define ARENA_BYTES (64 * 1024)

/* ---- freestanding runtime: raw syscalls, a counting arena allocator ---- */
static long sys_write(int fd, const void *buf, unsigned long len)
{
	long rc;

	__asm__ volatile("syscall" : "=a"(rc) : "0"(1L), "D"((long)fd), "S"(buf), "d"(len) : "rcx", "r11", "memory");
	return rc;
}

static void out(const char *s)
{
	unsigned long n = 0;

	while (s[n])
		n++;
	sys_write(1, s, n);
}

static void out_num(unsigned long v)
{
	char buf[24];
	int i = sizeof(buf) - 1;

	buf[i] = 0;
	do {
		buf[--i] = '0' + v % 10;
		v /= 10;
	} while (v);
	out(buf + i);
}

void *memset(void *dst, int c, size_t n)
{
	unsigned char *p = dst;

	while (n--)
		*p++ = (unsigned char)c;
	return dst;
}

static unsigned char arena[ARENA_BYTES] __attribute__((aligned(16)));
static size_t arena_used;
static long allocs_live;

void *kzalloc(size_t size, gfp_t flags)
{
	void *p;

	(void)flags;
	size = (size + 15) & ~15UL;
	if (arena_used + size > ARENA_BYTES)
		return NULL;
	p = arena + arena_used;
	arena_used += size;
	allocs_live++;
	return memset(p, 0, size);
}

void kfree(const void *ptr)
{
	if (ptr)
		allocs_live--;
}

/* ---- fake generic core: per-client handle table over a few buffer objects ---- */
struct fake_handle {
	bool used;
	u32 client;
	int bo;
};

struct fake_bo {
	u64 size;
	bool exported;
};

static struct {
	struct fake_handle handles[MAX_HANDLES];
	struct fake_bo bos[MAX_BOS];
	int nbos;
	int creates;
	int closes;
	int exports;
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

static int fake_export(void *c, u32 client, u32 handle, int *fd)
{
	int bo;

	(void)c;
	if (!handle || handle > MAX_HANDLES || !core.handles[handle - 1].used || core.handles[handle - 1].client != client)
		return -ENOENT;
	bo = core.handles[handle - 1].bo;
	core.bos[bo].exported = true;
	core.exports++;
	*fd = FD_BASE + bo;
	return 0;
}

static int fake_import(void *c, u32 client, int fd, u32 *handle, u64 *id, u64 *size)
{
	int bo = fd - FD_BASE;

	(void)c;
	if (bo < 0 || bo >= core.nbos || !core.bos[bo].exported)
		return -ENOENT;
	*id = BO_ID_BASE + bo;
	*size = core.bos[bo].size;
	return new_handle(client, bo, handle);
}

static const struct lkpi_gc_ops fake_ops = {
	fake_create, fake_close, fake_mmap, fake_export, fake_import,
};

static int open_handles(void)
{
	int i, n = 0;

	for (i = 0; i < MAX_HANDLES; i++)
		n += core.handles[i].used;
	return n;
}

/* ---- checks ---- */
static int passed, failed;

static void check(bool cond, const char *name)
{
	out("gembridge: ");
	out(name);
	out(cond ? " ok\n" : " FAIL\n");
	if (cond)
		passed++;
	else
		failed++;
}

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

	partial.prime_import = NULL;
	check(lkpi_gem_dev_init(&other, &partial, &core) == -EINVAL, "init refuses an incomplete ops table");
	check(lkpi_gem_create(dev, 1, 0, LKPI_GEM_PLACE_SYSTEM, &obj) == -EINVAL, "create refuses size 0");
	check(lkpi_gem_create(dev, 1, 4096, 0, &obj) == -EINVAL, "create refuses no placement");
	check(lkpi_gem_create(dev, 1, 4096, 0x80, &obj) == -EINVAL, "create refuses an unknown placement bit");
	check(core.creates == 0 && dev->live == 0, "refused creates never reach the core");
	check(lkpi_gem_create(dev, 1, 5000, LKPI_GEM_PLACE_VRAM, &obj) == 0 && obj && obj->handle && obj->size == 5000 &&
	      obj->placement == LKPI_GEM_PLACE_VRAM && dev->live == 1 && open_handles() == 1, "create makes one core handle");
	core.fail_create = true;
	check(lkpi_gem_create(dev, 1, 4096, LKPI_GEM_PLACE_SYSTEM, &obj) == -ENOMEM && dev->live == 1 && allocs_live == 1,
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
	check(lkpi_gem_mmap_offset(obj, &off) == 0 && off == MMAP_BASE + obj->handle * MMAP_STRIDE, "mmap offset comes from the core");
	lkpi_gem_get(obj);
	lkpi_gem_put(obj);
	check(core.closes == 0 && dev->live == 1, "a put with another reference left keeps the core handle");
	lkpi_gem_put(obj);
	check(core.closes == 1 && dev->live == 0 && open_handles() == 0 && core.bad_closes == 0, "the last put closes the core handle exactly once");
}

static void test_prime(struct lkpi_gem_dev *dev)
{
	struct lkpi_gem *obj = NULL, *same = NULL, *foreign = NULL, *again = NULL, *other_client = NULL;
	int fd = -1, fd2 = -1;

	reset_core(dev);
	lkpi_gem_create(dev, 3, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	check(lkpi_gem_prime_export(obj, &fd) == 0 && fd == FD_BASE && obj->refs == 2, "export takes one reference for the dma-buf");
	check(lkpi_gem_prime_export(obj, &fd2) == 0 && fd2 == fd && core.exports == 1 && obj->refs == 2, "a second export reuses the dma-buf");
	check(lkpi_gem_prime_import(dev, 3, fd, &same) == 0 && same == obj && obj->refs == 3, "importing our own export returns the same object");
	check(open_handles() == 1, "the duplicate core handle of that import is closed again");
	check(lkpi_gem_prime_import(dev, 3, 77, &foreign) == -ENOENT && dev->live == 1, "import of an unknown fd fails cleanly");
	check(lkpi_gem_prime_import(dev, 4, fd, &other_client) == 0 && other_client != obj && other_client->imported &&
	      other_client->size == 4096 && dev->live == 2, "another client gets its own imported view");
	check(lkpi_gem_prime_import(dev, 4, fd, &again) == 0 && again == other_client, "a repeated import finds that view");
	lkpi_gem_put(again);
	lkpi_gem_put(other_client);
	lkpi_gem_put(same);
	lkpi_gem_put(obj);
	check(dev->live == 1 && obj->exported, "the export keeps the object alive after every other put");
	lkpi_gem_prime_unexport(obj);
	check(dev->live == 0 && open_handles() == 0 && core.bad_closes == 0, "closing the dma-buf releases the object");
}

static void test_exit(struct lkpi_gem_dev *dev)
{
	struct lkpi_gem *obj = NULL;

	reset_core(dev);
	lkpi_gem_create(dev, 5, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	check(lkpi_gem_dev_exit(dev) == 1, "exit reports a leaked object");
	reset_core(dev);
	lkpi_gem_create(dev, 5, 4096, LKPI_GEM_PLACE_SYSTEM, &obj);
	lkpi_gem_put(obj);
	check(lkpi_gem_dev_exit(dev) == 0, "exit after all puts reports no leak");
}

int harness_main(void)
{
	struct lkpi_gem_dev dev;

	reset_core(&dev);
	test_init_and_create(&dev);
	test_refcount_and_mmap(&dev);
	test_prime(&dev);
	test_exit(&dev);
	out("gembridge: result pass=");
	out_num(passed);
	out(" fail=");
	out_num(failed);
	out("\n");
	return failed ? 1 : 0;
}

__attribute__((naked)) void _start(void)
{
	__asm__ volatile("xor %ebp, %ebp\n\tand $-16, %rsp\n\tcall harness_main\n\tmov %eax, %edi\n\tmov $231, %eax\n\tsyscall");
}
