#include "lkpi.h"

/* Below the 256 runs the kernel grants all packages together (bus/drvhw.fi MAX_RUNS). */
#define PAGE_ARENA_MAX 200
#define FIRST_ARENA_FRAMES 512ULL
#define WORD_BITS 64ULL
#define FRAME_BYTES 4096ULL
#define NOT_FOUND ((u64)-1)

struct page_arena {
	u64 base;
	u64 frames;
	u64 used;
	/* On the heap, sized for `frames`: one bit per frame, and the length of the run that starts at a frame. */
	u64 *bitmap;
	u16 *run_frames;
};

static struct page_arena page_arenas[PAGE_ARENA_MAX];
static unsigned int page_arena_count;

static bool frame_used(const struct page_arena *a, u64 frame)
{
	return a->bitmap[frame / WORD_BITS] & (1ULL << (frame % WORD_BITS));
}

static void frames_mark(struct page_arena *a, u64 first, u64 count, bool used)
{
	u64 frame;

	for (frame = first; frame < first + count; frame++) {
		if (used)
			a->bitmap[frame / WORD_BITS] |= 1ULL << (frame % WORD_BITS);
		else
			a->bitmap[frame / WORD_BITS] &= ~(1ULL << (frame % WORD_BITS));
	}
}

/* First free run of `count` frames whose frame number is a multiple of `align`. */
static u64 find_run(const struct page_arena *a, u64 count, u64 align)
{
	u64 frame = 0;
	u64 len = 0;

	if (a->frames - a->used < count)
		return NOT_FOUND;
	for (; frame < a->frames; frame++) {
		if (a->bitmap[frame / WORD_BITS] == ~0ULL) {
			frame |= WORD_BITS - 1;
			len = 0;
			continue;
		}
		len = frame_used(a, frame) ? 0 : len + 1;
		if (len >= count && !((a->base / FRAME_BYTES + frame + 1 - count) & (align - 1)))
			return frame + 1 - count;
	}
	return NOT_FOUND;
}

static void *take_run(struct page_arena *a, u64 first, u64 count)
{
	void *ptr = (void *)(a->base + first * FRAME_BYTES);

	frames_mark(a, first, count, true);
	a->run_frames[first] = count;
	a->used += count;
	return memset(ptr, 0, count * FRAME_BYTES);
}

static bool describe(struct page_arena *a, u64 frames)
{
	a->bitmap = kcalloc(DIV_ROUND_UP(frames, WORD_BITS), sizeof(*a->bitmap), 0);
	a->run_frames = kcalloc(frames, sizeof(*a->run_frames), 0);
	a->frames = frames;
	a->used = 0;
	return a->bitmap && a->run_frames;
}

static void forget(const struct page_arena *a)
{
	kfree(a->bitmap);
	kfree(a->run_frames);
}

/* A driver that needs a second arena is a big one: the later ones are as large as the kernel grants. Its memory for runs
 * gets fragmented, so a refused wish is halved rather than dropped to `count`: with `count` = 1 the arena table would fill
 * with single pages and every further page allocation of the driver would fail. */
static u64 take_frames(u64 count, u64 *granted)
{
	u64 wish = page_arena_count ? LKPI_PAGES_RUN_MAX : FIRST_ARENA_FRAMES;
	u64 base;

	for (; wish > count; wish /= 2) {
		base = k_frames(wish);
		if (base) {
			*granted = wish;
			return base;
		}
	}
	*granted = count;
	return k_frames(count);
}

static struct page_arena *grow(u64 count)
{
	struct page_arena *a = &page_arenas[page_arena_count];
	u64 frames;

	if (page_arena_count == PAGE_ARENA_MAX) {
		_printk("lkpi: page alloc %lu frames: page arenas exhausted, %lu KiB in use\n", (unsigned long)count,
			(unsigned long)(lkpi_pages_used() / 1024));
		return NULL;
	}
	a->base = take_frames(count, &frames);
	if (!a->base) {
		_printk("lkpi: page alloc %lu frames: no frames\n", (unsigned long)count);
		return NULL;
	}
	if (!describe(a, frames)) {
		forget(a);
		k_frames_free(a->base, frames);
		return NULL;
	}
	page_arena_count++;
	return a;
}

static struct page_arena *owner_of(const void *ptr)
{
	unsigned int i;

	for (i = 0; i < page_arena_count; i++) {
		u64 addr = (u64)ptr;

		if (addr >= page_arenas[i].base && addr < page_arenas[i].base + page_arenas[i].frames * FRAME_BYTES)
			return &page_arenas[i];
	}
	return NULL;
}

static void *pages_alloc(size_t size, u64 align)
{
	u64 count = (size + FRAME_BYTES - 1) / FRAME_BYTES;
	/* A new arena starts at any frame: this many always hold an aligned run. */
	u64 enough;
	struct page_arena *a;
	unsigned int i;
	u64 first;

	if (count == 0)
		count = 1;
	enough = count + align - 1;
	if (count > LKPI_PAGES_RUN_MAX) {
		_printk("lkpi: page alloc %lu too large\n", (unsigned long)size);
		return NULL;
	}
	for (i = 0; i < page_arena_count; i++) {
		first = find_run(&page_arenas[i], count, align);
		if (first != NOT_FOUND)
			return take_run(&page_arenas[i], first, count);
	}
	a = enough <= LKPI_PAGES_RUN_MAX ? grow(enough) : NULL;
	return a ? take_run(a, find_run(a, count, align), count) : NULL;
}

bool lkpi_pages_free(const void *ptr)
{
	struct page_arena *a = owner_of(ptr);
	u64 first;

	if (!a)
		return false;
	first = ((u64)ptr - a->base) / FRAME_BYTES;
	if (!a->run_frames[first]) {
		_printk("lkpi: double free of pages %p\n", ptr);
		return true;
	}
	frames_mark(a, first, a->run_frames[first], false);
	a->used -= a->run_frames[first];
	a->run_frames[first] = 0;
	if (a->used == 0 && a != &page_arenas[0]) {
		k_frames_free(a->base, a->frames);
		forget(a);
		if (a != &page_arenas[page_arena_count - 1])
			*a = page_arenas[page_arena_count - 1];
		page_arena_count--;
	}
	return true;
}

/* `align` is a power of two and at least a page. */
void *lkpi_alloc_aligned(size_t size, size_t align)
{
	if (align < FRAME_BYTES || (align & (align - 1))) {
		_printk("lkpi: unsupported alignment %lu\n", (unsigned long)align);
		return NULL;
	}
	return pages_alloc(size, align / FRAME_BYTES);
}

size_t lkpi_pages_used(void)
{
	size_t total = 0;
	unsigned int i;

	for (i = 0; i < page_arena_count; i++)
		total += page_arenas[i].used * FRAME_BYTES;
	return total;
}

void lkpi_pages_release(void)
{
	unsigned int i;

	for (i = 0; i < page_arena_count; i++)
		k_frames_free(page_arenas[i].base, page_arenas[i].frames);
	page_arena_count = 0;
}
