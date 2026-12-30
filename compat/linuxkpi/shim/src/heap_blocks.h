/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_HEAP_BLOCKS_H
#define LKPI_HEAP_BLOCKS_H

#include "lkpi.h"

/* Blocks of the heap: a run of memory is a chain of them without gaps, and the free ones stand in lists by size. Taking
 * and giving back touches a handful of blocks, however many there are: a driver does both dozens of times per job. */

#define HEAP_BLOCK_ALIGN 16ULL

struct heap_block {
	u32 size;
	u32 before;	/* size of the block in front, 0 = first of the run */
	u16 run;
	u16 last;	/* of the run */
	u32 state;
};

void heap_blocks_add_run(void *base, u64 bytes, unsigned int run);
/* The run must be one free block. */
void heap_blocks_drop_run(void *base);
/* A block with at least `need` bytes including its head; NULL = none free. */
struct heap_block *heap_blocks_take(u32 need);
/* False: this block is not in use. Otherwise `whole` says whether its run is one free block now. */
bool heap_blocks_give(struct heap_block *b, bool *whole);
bool heap_block_is_used(const struct heap_block *b);
/* False: this never was a block. */
bool heap_block_is_known(const struct heap_block *b);
struct heap_block *heap_block_behind(const struct heap_block *b);
void heap_blocks_forget(void);

#endif
