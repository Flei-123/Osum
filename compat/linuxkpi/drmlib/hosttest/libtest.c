// SPDX-License-Identifier: GPL-2.0-only
// Host test of Linux libraries compiled unmodified from the pinned tree and run on the shim: drm_mm (which stands on
// rbtree), list_sort and (fencetest.c) dma-fence. The models below are the reference; the Linux code is the unit under test.
#include <drm/drm_mm.h>
#include <linux/list_sort.h>
#include "../../hosttest/hostrt.h"
#include "drmtest.h"

#define PAGE 4096ULL
#define MM_PAGES 256
#define MM_BYTES (MM_PAGES * PAGE)
#define POOL 96
#define STEPS 1500
#define MAX_SIZE_PAGES 16
#define SORT_ITEMS 300
#define SORT_KEYS 20

/* A WARN in a Linux library means one of its own invariants broke: the test counts them instead of printing. */
static int warnings;

/* The shim's jiffy clock (src/time.c) is not linked into the host tests; the retry timeout of i2c.c reads it and nothing here advances it. */
volatile unsigned long jiffies;

void lkpi_warn_at(const char *file, int line, const char *func)
{
	(void)file;
	(void)line;
	(void)func;
	warnings++;
}

int drmtest_take_warnings(void)
{
	int taken = warnings;

	warnings = 0;
	return taken;
}

void *kmalloc(size_t size, gfp_t flags)
{
	return kzalloc(size, flags);
}

void *lkpi_alloc_aligned(size_t size, size_t align)
{
	size_t aligned;
	void *p;

	if (align < 16)
		align = 16;
	aligned = ((size_t)(unsigned long)(hostrt_arena + hostrt_used) + align - 1) & ~(align - 1);
	size = (size + 15) & ~15UL;
	if (aligned - (size_t)(unsigned long)hostrt_arena + size > HOSTRT_ARENA_BYTES)
		return NULL;
	hostrt_used = aligned - (size_t)(unsigned long)hostrt_arena + size;
	p = (void *)aligned;
	allocs_live++;
	return memset(p, 0, size);
}

/* The bump arena keeps no sizes: the copy may read past the old block, which stays inside the arena and is ignored by callers. */
void *krealloc(void *ptr, size_t size, gfp_t flags)
{
	void *copy = kzalloc(size, flags);

	if (copy && ptr)
		memcpy(copy, ptr, size);
	return copy;
}

void *kcalloc(size_t n, size_t size, gfp_t flags)
{
	return kzalloc(n * size, flags);
}

/* BUG_ON in a Linux library: its invariant is gone, nothing after this point means anything. */
void lkpi_halt(const char *file, int line)
{
	(void)line;
	out("lib: BUG in ");
	out(file);
	out("\n");
	__asm__ volatile("syscall" : : "a"(231L), "D"(2L));
	__builtin_unreachable();
}

int _printk(const char *fmt, ...)
{
	(void)fmt;
	return 0;
}

void drm_printf(struct drm_printer *p, const char *f, ...)
{
	(void)p;
	(void)f;
}

void drmtest_check(bool cond, const char *name)
{
	check(cond, "lib: ", name);
}

static u32 rng = 12345;

static u32 rnd(void)
{
	rng = rng * 1664525u + 1013904223u;
	return rng >> 8;
}

static struct drm_mm_node pool[POOL];
static bool live[POOL];

struct violations {
	int overlap_or_range, alignment, false_enospc, walk;
};

static bool overlaps_live(u64 start, u64 size)
{
	int i;

	for (i = 0; i < POOL; i++)
		if (live[i] && start < pool[i].start + pool[i].size && pool[i].start < start + size)
			return true;
	return false;
}

/* A refusal is only right if no aligned free range of that size exists in the model. */
static bool fits_somewhere(u64 size, u64 align)
{
	u64 start;

	for (start = 0; start + size <= MM_BYTES; start += PAGE)
		if ((!align || start % align == 0) && !overlaps_live(start, size))
			return true;
	return false;
}

static void walk_matches_model(struct drm_mm *mm, struct violations *v)
{
	struct drm_mm_node *entry;
	u64 prev_end = 0;
	int seen = 0, expect = 0, i;

	for (i = 0; i < POOL; i++)
		expect += live[i];
	drm_mm_for_each_node(entry, mm) {
		i = entry - pool;
		if (i < 0 || i >= POOL || !live[i] || entry->start < prev_end)
			v->walk++;
		prev_end = entry->start + entry->size;
		seen++;
	}
	if (seen != expect)
		v->walk++;
}

static void insert_one(struct drm_mm *mm, struct violations *v)
{
	static const u64 aligns[] = { 0, 0, 4 * PAGE, 16 * PAGE };
	static const enum drm_mm_insert_mode modes[] = { DRM_MM_INSERT_BEST, DRM_MM_INSERT_LOW, DRM_MM_INSERT_HIGH };
	int i = rnd() % POOL;
	u64 size = (1 + rnd() % MAX_SIZE_PAGES) * PAGE, align = aligns[rnd() % 4];
	int rc;

	if (live[i])
		return;
	rc = drm_mm_insert_node_in_range(mm, &pool[i], size, align, 0, 0, MM_BYTES, modes[rnd() % 3]);
	if (rc) {
		if (rc != -ENOSPC || fits_somewhere(size, align))
			v->false_enospc++;
		return;
	}
	if (pool[i].size != size || pool[i].start + size > MM_BYTES || overlaps_live(pool[i].start, size))
		v->overlap_or_range++;
	if (align && pool[i].start % align)
		v->alignment++;
	live[i] = true;
}

static void test_random(void)
{
	struct violations v = { 0 };
	struct drm_mm mm;
	int step, i;

	drm_mm_init(&mm, 0, MM_BYTES);
	for (step = 0; step < STEPS; step++) {
		if (rnd() % 3) {
			insert_one(&mm, &v);
		} else {
			i = rnd() % POOL;
			if (live[i]) {
				drm_mm_remove_node(&pool[i]);
				live[i] = false;
			}
		}
		walk_matches_model(&mm, &v);
	}
	for (i = 0; i < POOL; i++)
		if (live[i]) {
			drm_mm_remove_node(&pool[i]);
			live[i] = false;
		}
	check(!v.overlap_or_range, "lib: ", "drm_mm random inserts never overlap or leave the range");
	check(!v.alignment, "lib: ", "drm_mm honours the requested alignment");
	check(!v.false_enospc, "lib: ", "drm_mm refuses only when no aligned free range exists");
	check(!v.walk, "lib: ", "drm_mm node walk matches the model in address order");
	check(drm_mm_clean(&mm), "lib: ", "drm_mm is clean after removing every node");
	drm_mm_takedown(&mm);
}

static void test_reserve_and_merge(void)
{
	struct drm_mm_node a = { .start = 8 * PAGE, .size = 8 * PAGE }, over = { .start = 12 * PAGE, .size = 8 * PAGE };
	struct drm_mm_node adj = { .start = 0, .size = 8 * PAGE }, outside = { .start = 60 * PAGE, .size = 10 * PAGE };
	struct drm_mm_node whole = { 0 };
	struct drm_mm mm;

	drm_mm_init(&mm, 0, 64 * PAGE);
	check(drm_mm_reserve_node(&mm, &a) == 0 && drm_mm_node_allocated(&a), "lib: ", "drm_mm reserves a free range");
	check(drm_mm_reserve_node(&mm, &over) == -ENOSPC, "lib: ", "drm_mm refuses a range that overlaps a node");
	check(drm_mm_reserve_node(&mm, &adj) == 0, "lib: ", "drm_mm reserves the range right below it");
	check(drm_mm_reserve_node(&mm, &outside) == -ENOSPC, "lib: ", "drm_mm refuses a range beyond its end");
	drm_mm_remove_node(&a);
	drm_mm_remove_node(&adj);
	check(drm_mm_insert_node_in_range(&mm, &whole, 64 * PAGE, 0, 0, 0, 64 * PAGE, DRM_MM_INSERT_BEST) == 0 && whole.start == 0,
	      "lib: ", "drm_mm merges freed neighbours into one hole");
	drm_mm_remove_node(&whole);
	drm_mm_takedown(&mm);
}

struct item {
	struct list_head link;
	u32 key, seq;
};

static int item_cmp(void *priv, const struct list_head *a, const struct list_head *b)
{
	(void)priv;
	return (int)container_of(a, struct item, link)->key - (int)container_of(b, struct item, link)->key;
}

static void test_list_sort(void)
{
	static struct item items[SORT_ITEMS];
	LIST_HEAD(head);
	struct item *it;
	u32 prev_key = 0, prev_seq = 0, count = 0;
	bool ordered = true, stable = true;
	int i;

	for (i = 0; i < SORT_ITEMS; i++) {
		items[i].key = rnd() % SORT_KEYS;
		items[i].seq = i;
		list_add_tail(&items[i].link, &head);
	}
	list_sort(NULL, &head, item_cmp);
	list_for_each_entry(it, &head, link) {
		if (count && it->key < prev_key)
			ordered = false;
		if (count && it->key == prev_key && it->seq < prev_seq)
			stable = false;
		prev_key = it->key;
		prev_seq = it->seq;
		count++;
	}
	check(count == SORT_ITEMS && ordered, "lib: ", "list_sort orders every element");
	check(stable, "lib: ", "list_sort keeps equal keys in their original order");
}

int harness_main(void)
{
	test_random();
	test_reserve_and_merge();
	test_list_sort();
	test_fence();
	test_buddy();
	test_ww_mutex();
	test_resv();
	test_exec();
	test_xarray();
	test_fence_set();
	test_gem();
	test_rtmisc();
	test_strlib();
	test_scan();
	test_workers();
	test_arch();
	test_files();
	test_mm();
	test_dmabuf();
	test_drmcore();
	test_uaccess();
	test_i2c();
	check(!warnings, "lib: ", "no library WARN fired during the run");
	out("lib: result pass=");
	out_num(passed);
	out(" fail=");
	out_num(failed);
	out("\n");
	return failed ? 1 : 0;
}
