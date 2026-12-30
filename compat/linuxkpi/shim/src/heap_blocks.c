// SPDX-License-Identifier: GPL-2.0-only
#include "heap_blocks.h"
#include <linux/bitops.h>

#define USED 0x55534544u
#define FREE 0x46524545u
#define SPLIT_MIN 32U
/* Eight lists for every power of two from 32 bytes to 4 MiB: up to 256 bytes all blocks of a list have the same size. */
#define FIRST_POWER 5
#define PARTS_SHIFT 3
#define PARTS (1U << PARTS_SHIFT)
#define LISTS (18U * PARTS)
#define WORD_BITS 64U
#define LIST_WORDS ((LISTS + WORD_BITS - 1) / WORD_BITS)
/* Blocks looked at in the one list where some are too small. */
#define TRIES 8

/* Lies behind the head of a free block. */
struct links {
	struct heap_block *next;
	struct heap_block *prev;
};

static struct heap_block *lists[LISTS];
static u64 filled[LIST_WORDS];

static struct links *links_of(struct heap_block *b)
{
	return (struct links *)(b + 1);
}

static unsigned int list_of(u32 size)
{
	unsigned int power = fls(size) - 1;

	return (power - FIRST_POWER) * PARTS + ((size >> (power - PARTS_SHIFT)) & (PARTS - 1));
}

static void link_free(struct heap_block *b)
{
	unsigned int list = list_of(b->size);
	struct heap_block *head = lists[list];

	b->state = FREE;
	*links_of(b) = (struct links){ .next = head };
	if (head)
		links_of(head)->prev = b;
	lists[list] = b;
	filled[list / WORD_BITS] |= 1ULL << (list % WORD_BITS);
}

static void unlink_free(struct heap_block *b)
{
	unsigned int list = list_of(b->size);
	const struct links *l = links_of(b);

	if (l->next)
		links_of(l->next)->prev = l->prev;
	if (l->prev)
		links_of(l->prev)->next = l->next;
	else
		lists[list] = l->next;
	if (!lists[list])
		filled[list / WORD_BITS] &= ~(1ULL << (list % WORD_BITS));
}

struct heap_block *heap_block_behind(const struct heap_block *b)
{
	return b->last ? NULL : (struct heap_block *)((u64)b + b->size);
}

static struct heap_block *block_before(const struct heap_block *b)
{
	return b->before ? (struct heap_block *)((u64)b - b->before) : NULL;
}

static void set_size(struct heap_block *b, u32 size)
{
	struct heap_block *behind;

	b->size = size;
	behind = heap_block_behind(b);
	if (behind)
		behind->before = size;
}

static struct heap_block *first_list_above(unsigned int list)
{
	unsigned int word = list / WORD_BITS;
	u64 bits = list < LISTS ? filled[word] & (~0ULL << (list % WORD_BITS)) : 0;

	while (!bits && ++word < LIST_WORDS)
		bits = filled[word];
	return bits ? lists[word * WORD_BITS + __ffs(bits)] : NULL;
}

static struct heap_block *find(u32 need)
{
	unsigned int list = list_of(need);
	struct heap_block *b = lists[list];
	unsigned int tries;

	for (tries = 0; b && tries < TRIES; tries++) {
		if (b->size >= need)
			return b;
		b = links_of(b)->next;
	}
	return first_list_above(list + 1);
}

static void split(struct heap_block *b, u32 need)
{
	u32 left = b->size - need;
	struct heap_block *rest;

	if (left < SPLIT_MIN)
		return;
	rest = (struct heap_block *)((u64)b + need);
	*rest = (struct heap_block){ .before = need, .run = b->run, .last = b->last };
	b->size = need;
	b->last = 0;
	set_size(rest, left);
	link_free(rest);
}

struct heap_block *heap_blocks_take(u32 need)
{
	struct heap_block *b;

	if (need < SPLIT_MIN)
		need = SPLIT_MIN;
	b = find(need);
	if (!b)
		return NULL;
	unlink_free(b);
	split(b, need);
	b->state = USED;
	return b;
}

/* `b` becomes part of the block in front of it. Its head keeps saying FREE, for whoever frees it once more. */
static struct heap_block *merge(struct heap_block *front, struct heap_block *b)
{
	front->last = b->last;
	set_size(front, front->size + b->size);
	return front;
}

bool heap_blocks_give(struct heap_block *b, bool *whole)
{
	struct heap_block *behind = heap_block_behind(b);
	struct heap_block *before = block_before(b);

	if (b->state != USED)
		return false;
	b->state = FREE;
	if (behind && behind->state == FREE) {
		unlink_free(behind);
		merge(b, behind);
	}
	if (before && before->state == FREE) {
		unlink_free(before);
		b = merge(before, b);
	}
	link_free(b);
	*whole = !b->before && b->last;
	return true;
}

bool heap_block_is_used(const struct heap_block *b)
{
	return b->state == USED;
}

bool heap_block_is_known(const struct heap_block *b)
{
	return b->state == USED || b->state == FREE;
}

void heap_blocks_add_run(void *base, u64 bytes, unsigned int run)
{
	struct heap_block *b = base;

	*b = (struct heap_block){ .size = (u32)bytes, .run = (u16)run, .last = 1 };
	link_free(b);
}

void heap_blocks_drop_run(void *base)
{
	unlink_free(base);
}

void heap_blocks_forget(void)
{
	memset(lists, 0, sizeof(lists));
	memset(filled, 0, sizeof(filled));
}
