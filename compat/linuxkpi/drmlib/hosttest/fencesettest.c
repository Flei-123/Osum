// SPDX-License-Identifier: GPL-2.0-only
// dma-fence-array.c and dma-fence-chain.c (unmodified Linux) on the shim: the two fence containers the timeline
// objects of the DRM core are made of. An array signals when all (or any) of its fences did, a chain node is signaled
// only when its own fence and every earlier node are.
#include <linux/dma-fence-array.h>
#include <linux/dma-fence-chain.h>
#include <linux/slab.h>
#include "drmtest.h"

static DEFINE_SPINLOCK(set_lock);
static int set_released;
static const char *set_name(struct dma_fence *f) { (void)f; return "set"; }
static bool set_enable(struct dma_fence *f) { (void)f; return true; }
static void set_release(struct dma_fence *f) { (void)f; set_released++; }
static const struct dma_fence_ops set_ops = {
	.get_driver_name = set_name,
	.get_timeline_name = set_name,
	.enable_signaling = set_enable,
	.release = set_release,
};

static struct dma_fence members[4];

static void new_member(int i)
{
	dma_fence_init(&members[i], &set_ops, &set_lock, 100 + i, 1);
}

struct watch {
	struct dma_fence_cb cb;
	int fired;
};

static void watch_fn(struct dma_fence *f, struct dma_fence_cb *cb)
{
	(void)f;
	container_of(cb, struct watch, cb)->fired++;
}

static struct dma_fence_array *make_array(int first, bool on_any)
{
	struct dma_fence **set = kmalloc_array(2, sizeof(*set), GFP_KERNEL);

	new_member(first);
	new_member(first + 1);
	set[0] = &members[first];
	set[1] = &members[first + 1];
	return dma_fence_array_create(2, set, dma_fence_context_alloc(1), 1, on_any);
}

static void test_array(void)
{
	struct watch all = { 0 }, any = { 0 };
	struct dma_fence_array *all_of = make_array(0, false), *any_of = make_array(2, true);

	set_released = 0;
	drmtest_check(all_of && any_of, "fence array: creating an array takes the member fences");
	dma_fence_add_callback(&all_of->base, &all.cb, watch_fn);
	dma_fence_add_callback(&any_of->base, &any.cb, watch_fn);
	dma_fence_signal(&members[0]);
	drmtest_check(!all.fired && !dma_fence_is_signaled(&all_of->base), "fence array: an all-array waits for its last member");
	dma_fence_signal(&members[1]);
	drmtest_check(all.fired == 1 && dma_fence_is_signaled(&all_of->base), "fence array: the last member signals the array once");
	drmtest_check(!any.fired && !dma_fence_is_signaled(&any_of->base), "fence array: an unsignaled any-array stays pending");
	dma_fence_signal(&members[3]);
	drmtest_check(any.fired == 1 && dma_fence_is_signaled(&any_of->base), "fence array: one member signals an any-array");
	dma_fence_put(&all_of->base);
	dma_fence_put(&any_of->base);
	drmtest_check(set_released == 2, "fence array: releasing an array puts the members it owned");
}

static void test_chain(void)
{
	struct dma_fence_chain *first = dma_fence_chain_alloc(), *second = dma_fence_chain_alloc();
	struct dma_fence *tip;

	new_member(0);
	new_member(1);
	dma_fence_chain_init(first, NULL, &members[0], 1);
	dma_fence_chain_init(second, dma_fence_get(&first->base), &members[1], 2);
	tip = &second->base;
	drmtest_check(tip->context == first->base.context, "fence chain: a node shares the context of the chain it extends");
	dma_fence_signal(&members[1]);
	drmtest_check(!dma_fence_is_signaled(tip), "fence chain: a later fence signaled first does not signal the chain");
	dma_fence_signal(&members[0]);
	drmtest_check(dma_fence_is_signaled(&first->base) && dma_fence_is_signaled(tip),
		      "fence chain: the earliest fence completes every node");
	dma_fence_put(tip);
	dma_fence_put(&first->base);
}

void test_fence_set(void)
{
	test_array();
	test_chain();
}
