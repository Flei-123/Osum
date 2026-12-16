// SPDX-License-Identifier: GPL-2.0-only
// lib/xarray.c (unmodified Linux) on the shim: store, load, erase, ordered walk, marks and ID allocation against a flat
// model, on indices spread over every tree height. The node cache and its RCU free are the two things xarray.c takes from
// radix-tree.c; the test supplies them the way radix-tree.c does.
#include <linux/idr.h>
#include <linux/xarray.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <osum/drmrt.h>
#include "drmtest.h"

#define POOL 48
#define STEPS 3000
#define ALLOC_LAST 9

static u32 rng = 4242;

static u32 rnd(void)
{
	rng = rng * 1664525u + 1013904223u;
	return rng >> 8;
}

static unsigned long index_of[POOL];
static int values[POOL];
static bool present[POOL], marked[POOL];

static int model_first(bool only_marked)
{
	int i, best = -1;

	for (i = 0; i < POOL; i++)
		if (present[i] && (!only_marked || marked[i]) && (best < 0 || index_of[i] < index_of[best]))
			best = i;
	return best;
}

static int model_next(int after, bool only_marked)
{
	int i, best = -1;

	for (i = 0; i < POOL; i++)
		if (present[i] && (!only_marked || marked[i]) && index_of[i] > index_of[after] && (best < 0 || index_of[i] < index_of[best]))
			best = i;
	return best;
}

static void make_pool(void)
{
	int i, j;

	/* Spread over 0..2^30 with a growing range, so some indices share a leaf and some need a tall tree. */
	for (i = 0; i < POOL; i++) {
		bool unique;

		do {
			index_of[i] = rnd() % (1UL << (1 + i * 29 / POOL));
			unique = true;
			for (j = 0; j < i; j++)
				unique = unique && index_of[j] != index_of[i];
		} while (!unique);
	}
}

static bool one_step(struct xarray *xa, int *violations)
{
	int k = rnd() % POOL;
	unsigned long loaded = (unsigned long)xa_load(xa, index_of[k]);
	unsigned long expect = present[k] ? (unsigned long)&values[k] : 0;

	if (loaded != expect)
		(*violations)++;
	switch (rnd() % 4) {
	case 0:
	case 1:
		if (xa_err(xa_store(xa, index_of[k], &values[k], GFP_KERNEL)))
			(*violations)++;
		if (!present[k])
			marked[k] = false;
		present[k] = true;
		break;
	case 2:
		if ((unsigned long)xa_erase(xa, index_of[k]) != expect)
			(*violations)++;
		present[k] = marked[k] = false;
		break;
	default:
		if (present[k]) {
			xa_set_mark(xa, index_of[k], XA_MARK_1);
			marked[k] = true;
		}
	}
	if (present[k] && xa_get_mark(xa, index_of[k], XA_MARK_1) != marked[k])
		(*violations)++;
	return true;
}

static void test_random_against_model(void)
{
	struct xarray xa;
	long slab_before = drmtest_slab_live();
	int i, k, violations = 0, cursor, walk_errors = 0;
	unsigned long index;
	void *entry;

	xa_init(&xa);
	make_pool();
	for (i = 0; i < STEPS; i++)
		one_step(&xa, &violations);
	drmtest_check(violations == 0, "xarray: load, store, erase and marks agree with the model after 3000 random steps");
	cursor = model_first(false);
	xa_for_each(&xa, index, entry) {
		if (cursor < 0 || index != index_of[cursor] || entry != &values[cursor])
			walk_errors++;
		cursor = cursor < 0 ? cursor : model_next(cursor, false);
	}
	drmtest_check(!walk_errors && cursor < 0, "xarray: the walk visits every entry once, in index order");
	cursor = model_first(true);
	index = 0;
	for (entry = xa_find(&xa, &index, ULONG_MAX, XA_MARK_1); entry; entry = xa_find_after(&xa, &index, ULONG_MAX, XA_MARK_1)) {
		if (cursor < 0 || index != index_of[cursor])
			walk_errors++;
		cursor = cursor < 0 ? cursor : model_next(cursor, true);
	}
	drmtest_check(!walk_errors && cursor < 0, "xarray: a marked walk visits exactly the marked entries");
	for (k = 0; k < POOL; k++)
		xa_erase(&xa, index_of[k]);
	drmtest_check(xa_empty(&xa), "xarray: erasing every entry leaves an empty array");
	synchronize_rcu();
	drmtest_check(drmtest_slab_live() == slab_before, "xarray: the nodes of an emptied array are back in the slab");
	xa_destroy(&xa);
}

static void test_alloc_ids(void)
{
	struct xarray xa;
	static int token[ALLOC_LAST + 2];
	u32 id = 99;
	int i, in_order = 0;

	xa_init_flags(&xa, XA_FLAGS_ALLOC);
	for (i = 0; i <= ALLOC_LAST; i++)
		in_order += xa_alloc(&xa, &id, &token[i], XA_LIMIT(0, ALLOC_LAST), GFP_KERNEL) == 0 && id == (u32)i;
	drmtest_check(in_order == ALLOC_LAST + 1, "xarray: xa_alloc hands out the lowest free ID, 0 up to the limit");
	drmtest_check(xa_alloc(&xa, &id, &token[ALLOC_LAST + 1], XA_LIMIT(0, ALLOC_LAST), GFP_KERNEL) == -EBUSY,
		      "xarray: xa_alloc refuses when the range is full");
	xa_erase(&xa, 3);
	drmtest_check(xa_alloc(&xa, &id, &token[0], XA_LIMIT(0, ALLOC_LAST), GFP_KERNEL) == 0 && id == 3,
		      "xarray: an erased ID is the next one allocated");
	xa_destroy(&xa);
}

static void test_idr_destroy(void)
{
	struct idr idr;
	long slab_before;

	lkpi_rcu_flush();
	slab_before = drmtest_slab_live();
	static int payload[4];
	int i;

	idr_init(&idr);
	for (i = 0; i < 4; i++)
		xa_store(&idr.idr_rt, (unsigned long)(i * 128), &payload[i], GFP_KERNEL);
	drmtest_check(drmtest_slab_live() > slab_before, "idr: storing spread indices allocates tree nodes");
	idr_destroy(&idr);
	lkpi_rcu_flush();
	drmtest_check(drmtest_slab_live() == slab_before, "idr: idr_destroy releases every tree node");
}

void test_xarray(void)
{
	drmtest_check(lkpi_xarray_init() == 0, "xarray: the node cache is created");
	test_random_against_model();
	test_alloc_ids();
	test_idr_destroy();
}
