#include "heap_blocks.h"

#define ARENA_MAX 64
#define ARENA_FRAMES 64ULL
/* A driver that fills the small arenas gets big ones: there are ARENA_MAX of them. */
#define SMALL_ARENAS 16
#define BIG_ARENA_FRAMES 512ULL
#define FRAME_BYTES 4096ULL
#define RUN_FRAMES_MAX 1024ULL

/* Runs of the kernel. A slot keeps its number, blocks know it; base 0 = nothing there. */
struct arena {
	u64 base;
	u64 frames;
};

static struct arena arenas[ARENA_MAX];
static unsigned int arena_count;
/* An arena that is empty stays until a second one is: the next job wants it back. Slot + 1, 0 = none. */
static unsigned int spare;

static unsigned int free_slot(void)
{
	unsigned int i;

	for (i = 0; i < ARENA_MAX && arenas[i].base; i++)
		;
	return i;
}

static u64 run_from_kernel(u64 *frames)
{
	u64 base = 0;

	if (arena_count >= SMALL_ARENAS && *frames < BIG_ARENA_FRAMES && (base = k_frames(BIG_ARENA_FRAMES))) {
		*frames = BIG_ARENA_FRAMES;
		return base;
	}
	if (*frames < ARENA_FRAMES)
		*frames = ARENA_FRAMES;
	return k_frames(*frames);
}

static bool grow(u64 need)
{
	u64 frames = (need + FRAME_BYTES - 1) / FRAME_BYTES;
	unsigned int slot = free_slot();
	u64 base;

	if (slot == ARENA_MAX) {
		_printk("lkpi: kmalloc %lu: arenas exhausted\n", (unsigned long)need);
		return false;
	}
	base = run_from_kernel(&frames);
	if (!base) {
		_printk("lkpi: kmalloc %lu: no frames\n", (unsigned long)need);
		return false;
	}
	arenas[slot] = (struct arena){ base, frames };
	arena_count++;
	heap_blocks_add_run((void *)base, frames * FRAME_BYTES, slot);
	return true;
}

static void drop(unsigned int slot)
{
	heap_blocks_drop_run((void *)arenas[slot].base);
	k_frames_free(arenas[slot].base, arenas[slot].frames);
	arenas[slot].base = 0;
	arena_count--;
}

static void note_empty(unsigned int slot)
{
	if (spare && spare != slot + 1)
		drop(slot);
	else
		spare = slot + 1;
}

void *kmalloc(size_t size, gfp_t flags)
{
	struct heap_block *b;
	u32 need;

	(void)flags;
	if (size == 0)
		size = 1;
	if (size > RUN_FRAMES_MAX * FRAME_BYTES - sizeof(*b)) {
		_printk("lkpi: kmalloc %lu too large\n", (unsigned long)size);
		return NULL;
	}
	need = ALIGN((u64)size + sizeof(*b), HEAP_BLOCK_ALIGN);
	b = heap_blocks_take(need);
	if (!b && grow(need))
		b = heap_blocks_take(need);
	if (!b)
		return NULL;
	if (spare == b->run + 1U)
		spare = 0;
	return b + 1;
}

void *kzalloc(size_t size, gfp_t flags)
{
	void *ptr = kmalloc(size, flags);

	if (ptr)
		memset(ptr, 0, size);
	return ptr;
}

void *kcalloc(size_t count, size_t size, gfp_t flags)
{
	if (size && count > (size_t)-1 / size)
		return NULL;
	return kzalloc(count * size, flags);
}

/* Usable bytes of an allocation: the block rounds the request up to HEAP_BLOCK_ALIGN, drivers may use all of it. */
size_t ksize(const void *ptr)
{
	return ptr ? ((const struct heap_block *)ptr - 1)->size - sizeof(struct heap_block) : 0;
}

void *krealloc(void *ptr, size_t size, gfp_t flags)
{
	size_t old;
	void *fresh;

	if (!ptr)
		return kmalloc(size, flags);
	if (size == 0) {
		kfree(ptr);
		return NULL;
	}
	old = ksize(ptr);
	if (size <= old)
		return ptr;
	fresh = kmalloc(size, flags);
	if (!fresh)
		return NULL;
	memcpy(fresh, ptr, old);
	kfree(ptr);
	return fresh;
}

void kfree(const void *ptr)
{
	struct heap_block *b = (struct heap_block *)ptr - 1;
	bool whole = false;

	if (!ptr || (!((u64)ptr % FRAME_BYTES) && lkpi_pages_free(ptr)))
		return;
	if (!heap_block_is_known(b))
		_printk("lkpi: free of unknown pointer %p\n", ptr);
	else if (!heap_blocks_give(b, &whole))
		_printk("lkpi: double free %p\n", ptr);
	else if (whole)
		note_empty(b->run);
}

size_t lkpi_heap_used(void)
{
	size_t total = lkpi_pages_used();
	const struct heap_block *b;
	unsigned int i;

	for (i = 0; i < ARENA_MAX; i++) {
		for (b = (const struct heap_block *)arenas[i].base; b; b = heap_block_behind(b)) {
			if (heap_block_is_used(b))
				total += b->size;
		}
	}
	return total;
}

void lkpi_heap_release(void)
{
	unsigned int i;

	lkpi_pages_release();
	heap_blocks_forget();
	for (i = 0; i < ARENA_MAX; i++) {
		if (arenas[i].base)
			k_frames_free(arenas[i].base, arenas[i].frames);
		arenas[i].base = 0;
	}
	arena_count = 0;
	spare = 0;
}
