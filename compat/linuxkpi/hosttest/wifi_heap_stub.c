#include <linux/kernel.h>

/* The rtw89 sizes test keeps two RX rings of 256 skbs of ~11.5 KiB (16 KiB size class) alive: 8 MiB. */
#define ARENA_BYTES (1u << 24)
#define MIN_CLASS 5
#define MAX_CLASS 20

struct block {
	u64 class;
	struct block *next;
};

static u8 arena[ARENA_BYTES] __attribute__((aligned(16)));
static u64 used;
static u64 live;
static struct block *free_list[MAX_CLASS + 1];

void *kzalloc(size_t size, gfp_t flags)
{
	u64 class = MIN_CLASS;
	struct block *b;
	u8 *p;
	u64 i;

	(void)flags;
	while (((u64)1 << class) < size + sizeof(*b) && class <= MAX_CLASS)
		class++;
	if (class > MAX_CLASS)
		return NULL;
	b = free_list[class];
	if (b)
		free_list[class] = b->next;
	else {
		if (used + ((u64)1 << class) > ARENA_BYTES)
			return NULL;
		b = (struct block *)(arena + used);
		used += (u64)1 << class;
		b->class = class;
	}
	live += (u64)1 << class;
	p = (u8 *)(b + 1);
	for (i = 0; i < ((u64)1 << class) - sizeof(*b); i++)
		p[i] = 0;
	return p;
}

void *kmalloc(size_t size, gfp_t flags)
{
	return kzalloc(size, flags);
}

void *lkpi_alloc_aligned(size_t size, size_t align)
{
	u64 class = MIN_CLASS;
	struct block *b;
	u8 *p;
	u64 i;

	while (((u64)1 << class) < size + sizeof(*b) && class <= MAX_CLASS)
		class++;
	if (class > MAX_CLASS)
		return NULL;
	while ((((u64)arena + used + sizeof(*b)) & (align - 1)) != 0)
		used++;
	if (used + ((u64)1 << class) > ARENA_BYTES)
		return NULL;
	b = (struct block *)(arena + used);
	used += (u64)1 << class;
	b->class = class;
	live += (u64)1 << class;
	p = (u8 *)(b + 1);
	for (i = 0; i < ((u64)1 << class) - sizeof(*b); i++)
		p[i] = 0;
	return p;
}

size_t lkpi_heap_used(void)
{
	return live;
}

void kfree(const void *ptr)
{
	struct block *b;

	if (!ptr)
		return;
	b = (struct block *)ptr - 1;
	live -= (u64)1 << b->class;
	b->next = free_list[b->class];
	free_list[b->class] = b;
}

void *krealloc(void *ptr, size_t size, gfp_t flags)
{
	struct block *b;
	u64 room;
	u8 *fresh;

	if (!ptr)
		return kmalloc(size, flags);
	b = (struct block *)ptr - 1;
	room = ((u64)1 << b->class) - sizeof(*b);
	if (size <= room)
		return ptr;
	fresh = kmalloc(size, flags);
	if (!fresh)
		return NULL;
	memcpy(fresh, ptr, room);
	kfree(ptr);
	return fresh;
}

size_t strlen(const char *text)
{
	size_t n = 0;

	while (text[n])
		n++;
	return n;
}

void *memcpy(void *dst, const void *src, size_t count)
{
	u8 *to = dst;
	const u8 *from = src;

	while (count--)
		*to++ = *from++;
	return dst;
}

void *memset(void *dst, int value, size_t count)
{
	u8 *to = dst;

	while (count--)
		*to++ = (u8)value;
	return dst;
}

int memcmp(const void *a, const void *b, size_t count)
{
	const u8 *left = a;
	const u8 *right = b;

	while (count--) {
		if (*left != *right)
			return *left - *right;
		left++;
		right++;
	}
	return 0;
}
