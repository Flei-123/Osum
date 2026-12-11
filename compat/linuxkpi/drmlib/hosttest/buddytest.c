// SPDX-License-Identifier: GPL-2.0-only
// drivers/gpu/buddy.c (unmodified Linux) on the shim: the buddy allocator against a page-ownership model. The model knows
// which page belongs to which allocation; the allocator is right when blocks never overlap, stay aligned to their own
// size, honour the range and account the free space exactly, and when a full free merges back to the root blocks.
#include <linux/gpu_buddy.h>
#include <linux/slab.h>
#include <linux/string.h>
#include "drmtest.h"

#define CHUNK 4096ULL
/* Not a power of two: the allocator keeps one root block per set bit (0b1111101000 = 6 roots). */
#define TOTAL_PAGES 1000
#define TOTAL_BYTES (TOTAL_PAGES * CHUNK)
#define LIVE_MAX 48
#define STEPS 700
#define MAX_PAGES 70
#define SLAB_SLOTS 4096
#define SLAB_SLOT_BYTES 128

/* Slab with recycling: the host arena never gives memory back and the allocator churns through blocks. */
struct kmem_cache {
	unsigned int size;
};

static struct kmem_cache slab;
static unsigned char slab_mem[SLAB_SLOTS][SLAB_SLOT_BYTES];
static bool slab_used[SLAB_SLOTS];
static int slab_live;

struct kmem_cache *kmem_cache_create(const char *name, unsigned int size, unsigned int align, unsigned long flags,
				     void (*ctor)(void *))
{
	(void)name;
	(void)align;
	(void)flags;
	(void)ctor;
	if (size > SLAB_SLOT_BYTES)
		return NULL;
	slab.size = size;
	return &slab;
}

void *kmem_cache_zalloc(struct kmem_cache *cache, gfp_t flags)
{
	int i;

	(void)flags;
	for (i = 0; i < SLAB_SLOTS; i++) {
		if (slab_used[i])
			continue;
		slab_used[i] = true;
		slab_live++;
		return memset(slab_mem[i], 0, cache->size);
	}
	return NULL;
}

void kmem_cache_free(struct kmem_cache *cache, void *obj)
{
	(void)cache;
	slab_used[((unsigned char *)obj - &slab_mem[0][0]) / SLAB_SLOT_BYTES] = false;
	slab_live--;
}

void kmem_cache_destroy(struct kmem_cache *cache)
{
	(void)cache;
}

int cond_resched(void)
{
	return 0;
}

/* The compiler's population-count helper (no POPCNT in the freestanding build): hweight64() in the allocator calls it. */
int __popcountdi2(long long x)
{
	unsigned long long v = (unsigned long long)x;
	int n = 0;

	for (; v; v &= v - 1)
		n++;
	return n;
}

/* module_init()/module_exit() of buddy.c are aliases the shim names like this: they create and drop the block slab. */
extern int lkpi_driver_init(void);
extern void lkpi_driver_exit(void);

static u32 rng = 777;

static u32 rnd(void)
{
	rng = rng * 1664525u + 1013904223u;
	return rng >> 8;
}

struct alloc {
	struct list_head blocks;
	bool live;
};

struct violations {
	int out_of_range, unaligned, overlap, short_alloc, outside_request, not_contiguous, false_enospc, accounting;
};

static struct gpu_buddy mm;
static struct alloc allocs[LIVE_MAX];
static u16 owner[TOTAL_PAGES];
static u64 model_free = TOTAL_PAGES;

static u64 free_in(u64 first, u64 last)
{
	u64 p, n = 0;

	for (p = first; p < last; p++)
		n += !owner[p];
	return n;
}

static bool range_is_free(u64 first, u64 last)
{
	return free_in(first, last) == last - first;
}

/* Walk the blocks of one allocation, mark or unmark their pages and report the covered span. */
static u64 account(struct alloc *a, u16 mark, struct violations *v, u64 *lo, u64 *hi)
{
	struct gpu_buddy_block *b;
	u64 sum = 0, off, pages, p;

	*lo = ~0ULL;
	*hi = 0;
	list_for_each_entry(b, &a->blocks, link) {
		off = gpu_buddy_block_offset(b) / CHUNK;
		pages = gpu_buddy_block_size(&mm, b) / CHUNK;
		if (off + pages > TOTAL_PAGES) {
			v->out_of_range++;
			continue;
		}
		if (off % pages)
			v->unaligned++;
		for (p = off; p < off + pages; p++) {
			if (mark && owner[p])
				v->overlap++;
			owner[p] = mark;
		}
		sum += pages;
		*lo = off < *lo ? off : *lo;
		*hi = off + pages > *hi ? off + pages : *hi;
	}
	return sum;
}

static const unsigned long flag_sets[] = {
	0, 0, GPU_BUDDY_TOPDOWN_ALLOCATION, GPU_BUDDY_RANGE_ALLOCATION, GPU_BUDDY_CONTIGUOUS_ALLOCATION,
	GPU_BUDDY_RANGE_ALLOCATION | GPU_BUDDY_TOPDOWN_ALLOCATION,
};

static void alloc_one(struct violations *v)
{
	u64 pages = 1 + rnd() % MAX_PAGES, first = 0, last = TOTAL_PAGES, sum, lo, hi;
	unsigned long flags = flag_sets[rnd() % ARRAY_SIZE(flag_sets)];
	int id = rnd() % LIVE_MAX, rc;
	struct alloc *a = &allocs[id];
	bool contiguous = flags & GPU_BUDDY_CONTIGUOUS_ALLOCATION, exact;

	if (a->live)
		return;
	if (flags & GPU_BUDDY_RANGE_ALLOCATION) {
		first = rnd() % (TOTAL_PAGES - pages);
		last = first + pages + (rnd() % 3 ? rnd() % 200 : 0);
		last = last > TOTAL_PAGES ? TOTAL_PAGES : last;
	}
	exact = first + pages == last;
	INIT_LIST_HEAD(&a->blocks);
	rc = gpu_buddy_alloc_blocks(&mm, first * CHUNK, last * CHUNK, pages * CHUNK, CHUNK, &a->blocks, flags);
	if (rc) {
		/* A refusal is right when the range cannot hold the request (an exact range: when any page of it is taken). */
		bool justified = exact ? !range_is_free(first, last) : free_in(first, last) < pages;

		if (rc != -ENOSPC || (!contiguous && !justified))
			v->false_enospc++;
		return;
	}
	sum = account(a, id + 1, v, &lo, &hi);
	a->live = true;
	model_free -= sum;
	if (sum < pages || (!contiguous && sum != pages))
		v->short_alloc++;
	if ((flags & GPU_BUDDY_RANGE_ALLOCATION) && (lo < first || hi > last))
		v->outside_request++;
	if (contiguous && hi - lo != sum)
		v->not_contiguous++;
}

static void free_one(void)
{
	struct violations ignored = { 0 };
	struct alloc *a = &allocs[rnd() % LIVE_MAX];
	u64 lo, hi;

	if (!a->live)
		return;
	model_free += account(a, 0, &ignored, &lo, &hi);
	gpu_buddy_free_list(&mm, &a->blocks, 0);
	a->live = false;
}

static void test_random(void)
{
	struct violations v = { 0 };
	int step, i;

	for (step = 0; step < STEPS; step++) {
		if (rnd() % 5 < 3)
			alloc_one(&v);
		else
			free_one();
		if (mm.avail != model_free * CHUNK)
			v.accounting++;
	}
	for (i = 0; i < LIVE_MAX; i++)
		if (allocs[i].live) {
			struct violations ignored = { 0 };
			u64 lo, hi;

			model_free += account(&allocs[i], 0, &ignored, &lo, &hi);
			gpu_buddy_free_list(&mm, &allocs[i].blocks, 0);
			allocs[i].live = false;
		}
	drmtest_check(!v.out_of_range && !v.overlap, "drm_buddy random allocations never overlap or leave the managed space");
	drmtest_check(!v.unaligned, "drm_buddy blocks stay aligned to their own size");
	drmtest_check(!v.short_alloc, "drm_buddy returns exactly the requested pages (at least, for a contiguous request)");
	drmtest_check(!v.outside_request && !v.not_contiguous, "drm_buddy honours the requested range and contiguity");
	drmtest_check(!v.false_enospc, "drm_buddy refuses only when the request cannot fit");
	drmtest_check(!v.accounting && mm.avail == mm.size, "drm_buddy free-space accounting equals the model after every step");
}

/* Everything freed must have merged back to the root blocks: one full allocation returns exactly one block per root. */
static void test_merge_and_exhaustion(void)
{
	struct violations v = { 0 };
	struct alloc all = { .live = false };
	struct list_head extra;
	struct gpu_buddy_block *b;
	u64 sum, lo, hi, count = 0;

	INIT_LIST_HEAD(&all.blocks);
	INIT_LIST_HEAD(&extra);
	drmtest_check(gpu_buddy_alloc_blocks(&mm, 0, TOTAL_BYTES, TOTAL_BYTES, CHUNK, &all.blocks, 0) == 0,
		      "drm_buddy hands out the whole space after everything was freed");
	list_for_each_entry(b, &all.blocks, link)
		count++;
	sum = account(&all, 99, &v, &lo, &hi);
	drmtest_check(count == mm.n_roots && sum == TOTAL_PAGES && !v.overlap, "drm_buddy merged every freed block back to its root");
	drmtest_check(mm.avail == 0 && gpu_buddy_alloc_blocks(&mm, 0, TOTAL_BYTES, CHUNK, CHUNK, &extra, 0) == -ENOSPC,
		      "drm_buddy reports -ENOSPC when the space is used up");
	gpu_buddy_free_list(&mm, &all.blocks, 0);
	drmtest_check(mm.avail == mm.size, "drm_buddy returns the whole space on free");
}

static void test_argument_checks(void)
{
	struct list_head blocks;
	struct gpu_buddy tmp;

	INIT_LIST_HEAD(&blocks);
	drmtest_check(gpu_buddy_init(&tmp, TOTAL_BYTES, CHUNK / 2) == -EINVAL, "drm_buddy refuses a chunk size below 4 KiB");
	drmtest_check(gpu_buddy_init(&tmp, TOTAL_BYTES, 3 * CHUNK) == -EINVAL, "drm_buddy refuses a chunk size that is not a power of two");
	drmtest_check(gpu_buddy_alloc_blocks(&mm, 0, TOTAL_BYTES, CHUNK / 2, CHUNK, &blocks, 0) == -EINVAL,
		      "drm_buddy refuses a request below one chunk");
	drmtest_check(gpu_buddy_alloc_blocks(&mm, 0, TOTAL_BYTES + CHUNK, CHUNK, CHUNK, &blocks, 0) == -EINVAL,
		      "drm_buddy refuses a range beyond the managed space");
}

void test_buddy(void)
{
	int i;

	drmtest_check(lkpi_driver_init() == 0, "drm_buddy creates its block slab");
	drmtest_check(gpu_buddy_init(&mm, TOTAL_BYTES, CHUNK) == 0 && mm.n_roots == 6 && mm.avail == TOTAL_BYTES,
		      "drm_buddy splits a 1000-page space into 6 roots");
	test_random();
	test_merge_and_exhaustion();
	test_argument_checks();
	gpu_buddy_fini(&mm);
	lkpi_driver_exit();
	for (i = 0; i < LIVE_MAX; i++)
		allocs[i].live = false;
	drmtest_check(slab_live == 0, "drm_buddy returned every block to the slab on fini");
}
