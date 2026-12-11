// SPDX-License-Identifier: GPL-2.0-only
// dma-resv.c (unmodified Linux) on the shim: which fences a usage class sees, when a reservation counts as signaled, which
// fences a new fence replaces, waiting and copying, against explicit expectations. Usage ranks: KERNEL < WRITE < READ <
// BOOKKEEP, a query sees every fence of its own rank or a stronger one.
#include <linux/dma-resv.h>
#include "drmtest.h"

static DEFINE_SPINLOCK(resv_fence_lock);
static const char *resv_name(struct dma_fence *f) { (void)f; return "resv"; }
static const struct dma_fence_ops resv_ops = { .get_driver_name = resv_name, .get_timeline_name = resv_name };

static struct dma_fence fences[6];
static struct dma_resv resv, other;

static void new_fence(int i, u64 context, u64 seqno)
{
	dma_fence_init(&fences[i], &resv_ops, &resv_fence_lock, context, seqno);
}

static unsigned int visible(struct dma_resv *obj, enum dma_resv_usage usage)
{
	struct dma_resv_iter cursor;
	struct dma_fence *fence;
	unsigned int n = 0;

	dma_resv_for_each_fence(&cursor, obj, usage, fence)
		n++;
	return n;
}

static bool sees(struct dma_resv *obj, enum dma_resv_usage usage, struct dma_fence *wanted)
{
	struct dma_resv_iter cursor;
	struct dma_fence *fence;

	dma_resv_for_each_fence(&cursor, obj, usage, fence)
		if (fence == wanted)
			return true;
	return false;
}

static void test_usage_classes(void)
{
	dma_resv_init(&resv);
	dma_resv_lock(&resv, NULL);
	drmtest_check(dma_resv_test_signaled(&resv, DMA_RESV_USAGE_BOOKKEEP), "dma-resv: an empty reservation counts as signaled");
	drmtest_check(dma_resv_reserve_fences(&resv, 3) == 0, "dma-resv: reserving fence slots succeeds");
	new_fence(0, 1, 1);
	new_fence(1, 2, 1);
	new_fence(2, 3, 1);
	dma_resv_add_fence(&resv, &fences[0], DMA_RESV_USAGE_WRITE);
	dma_resv_add_fence(&resv, &fences[1], DMA_RESV_USAGE_READ);
	dma_resv_add_fence(&resv, &fences[2], DMA_RESV_USAGE_BOOKKEEP);
	drmtest_check(visible(&resv, DMA_RESV_USAGE_KERNEL) == 0, "dma-resv: the kernel class sees no user fence");
	drmtest_check(visible(&resv, DMA_RESV_USAGE_WRITE) == 1 && sees(&resv, DMA_RESV_USAGE_WRITE, &fences[0]),
		      "dma-resv: the write class sees only the write fence");
	drmtest_check(visible(&resv, DMA_RESV_USAGE_READ) == 2, "dma-resv: the read class sees write and read fences");
	drmtest_check(visible(&resv, DMA_RESV_USAGE_BOOKKEEP) == 3, "dma-resv: the bookkeeping class sees all fences");
	drmtest_check(kref_read(&fences[0].refcount) == 2, "dma-resv: adding a fence takes one reference");
	dma_resv_unlock(&resv);
}

static void test_signaled_by_class(void)
{
	drmtest_check(!dma_resv_test_signaled(&resv, DMA_RESV_USAGE_WRITE), "dma-resv: a pending write fence is not signaled");
	dma_fence_signal(&fences[0]);
	drmtest_check(dma_resv_test_signaled(&resv, DMA_RESV_USAGE_WRITE), "dma-resv: the write class is signaled once its fence is");
	drmtest_check(!dma_resv_test_signaled(&resv, DMA_RESV_USAGE_READ), "dma-resv: the read class still waits for its own fence");
	dma_fence_signal(&fences[1]);
	drmtest_check(dma_resv_test_signaled(&resv, DMA_RESV_USAGE_READ) && !dma_resv_test_signaled(&resv, DMA_RESV_USAGE_BOOKKEEP),
		      "dma-resv: the bookkeeping class waits for the last fence");
	dma_fence_signal(&fences[2]);
	drmtest_check(dma_resv_test_signaled(&resv, DMA_RESV_USAGE_BOOKKEEP), "dma-resv: all fences signaled means signaled");
	dma_resv_lock(&resv, NULL);
	dma_resv_fini(&resv);
	drmtest_check(kref_read(&fences[0].refcount) == 1, "dma-resv: fini drops the references the reservation took");
}

static void test_replacement(void)
{
	dma_resv_init(&resv);
	dma_resv_lock(&resv, NULL);
	dma_resv_reserve_fences(&resv, 4);
	new_fence(0, 10, 1);
	new_fence(1, 10, 2);
	new_fence(2, 10, 3);
	dma_resv_add_fence(&resv, &fences[0], DMA_RESV_USAGE_WRITE);
	dma_resv_add_fence(&resv, &fences[1], DMA_RESV_USAGE_WRITE);
	drmtest_check(visible(&resv, DMA_RESV_USAGE_BOOKKEEP) == 1 && sees(&resv, DMA_RESV_USAGE_BOOKKEEP, &fences[1]),
		      "dma-resv: a later fence of the same context and usage replaces the earlier one");
	drmtest_check(kref_read(&fences[0].refcount) == 1, "dma-resv: the replaced fence loses the reservation's reference");
	dma_resv_add_fence(&resv, &fences[2], DMA_RESV_USAGE_READ);
	drmtest_check(visible(&resv, DMA_RESV_USAGE_BOOKKEEP) == 2, "dma-resv: a weaker usage of the same context does not replace the stronger fence");
	new_fence(3, 11, 1);
	new_fence(4, 12, 1);
	dma_fence_signal(&fences[3]);
	dma_resv_reserve_fences(&resv, 1);
	dma_resv_add_fence(&resv, &fences[3], DMA_RESV_USAGE_BOOKKEEP);
	dma_resv_add_fence(&resv, &fences[4], DMA_RESV_USAGE_BOOKKEEP);
	drmtest_check(visible(&resv, DMA_RESV_USAGE_BOOKKEEP) == 3 && !sees(&resv, DMA_RESV_USAGE_BOOKKEEP, &fences[3]),
		      "dma-resv: a signaled fence is replaced whatever its context");
	dma_resv_unlock(&resv);
}

static void signal_fence_5(void) { dma_fence_signal(&fences[5]); }

static void test_wait_and_copy(void)
{
	long left;

	drmtest_check(dma_resv_wait_timeout(&other, DMA_RESV_USAGE_BOOKKEEP, false, 7) == 7 ||
		      (dma_resv_init(&other), dma_resv_wait_timeout(&other, DMA_RESV_USAGE_BOOKKEEP, false, 7) == 7),
		      "dma-resv: waiting on an empty reservation returns the timeout");
	drmtest_check(dma_resv_wait_timeout(&resv, DMA_RESV_USAGE_BOOKKEEP, false, 5) == 0, "dma-resv: a wait on a pending fence times out");
	new_fence(5, 20, 1);
	dma_resv_lock(&other, NULL);
	dma_resv_reserve_fences(&other, 1);
	dma_resv_add_fence(&other, &fences[5], DMA_RESV_USAGE_READ);
	dma_resv_unlock(&other);
	drmtest_on_sleep(signal_fence_5);
	left = dma_resv_wait_timeout(&other, DMA_RESV_USAGE_READ, false, 5);
	drmtest_check(left > 0 && dma_fence_is_signaled(&fences[5]), "dma-resv: a fence signaled during the wait ends it early");
	dma_resv_lock(&resv, NULL);
	dma_resv_lock(&other, NULL);
	drmtest_check(dma_resv_copy_fences(&other, &resv) == 0 && visible(&other, DMA_RESV_USAGE_BOOKKEEP) == visible(&resv, DMA_RESV_USAGE_BOOKKEEP),
		      "dma-resv: a copy holds the same number of fences as its source");
	drmtest_check(kref_read(&fences[2].refcount) == 3, "dma-resv: the copy took its own reference of each fence");
	dma_resv_unlock(&other);
	dma_resv_unlock(&resv);
}

void test_resv(void)
{
	test_usage_classes();
	test_signaled_by_class();
	test_replacement();
	test_wait_and_copy();
}
