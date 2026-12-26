// SPDX-License-Identifier: GPL-2.0-only
// ww_mutex of the shim runtime (shim/drmrt/ww_mutex.c) through the dma_resv locks DRM uses it for: the wait-die rules
// against explicit expectations. The "other context" is a hook that unlocks while the waiter would sleep.
#include <linux/dma-resv.h>
#include "../../shim/src/flow.h"
#include "drmtest.h"

static struct dma_resv res_a, res_b, res_c;
static struct ww_acquire_ctx older, younger;
static int hook_runs;
static struct dma_resv *hook_unlocks;

static void holder_finishes(void)
{
	hook_runs++;
	dma_resv_unlock(hook_unlocks);
}

static void release_all(void)
{
	struct dma_resv *all[] = { &res_a, &res_b, &res_c };
	int i;

	for (i = 0; i < 3; i++)
		if (dma_resv_is_locked(all[i]))
			dma_resv_unlock(all[i]);
	drmtest_on_lock_wait(NULL);
}

static void test_plain_locking(void)
{
	drmtest_check(dma_resv_lock(&res_a, NULL) == 0 && dma_resv_is_locked(&res_a), "ww_mutex: a plain lock takes a free mutex");
	drmtest_check(!dma_resv_trylock(&res_a), "ww_mutex: trylock fails on a held mutex");
	dma_resv_unlock(&res_a);
	drmtest_check(!dma_resv_is_locked(&res_a), "ww_mutex: unlock frees the mutex");
	drmtest_check(dma_resv_trylock(&res_a) && dma_resv_is_locked(&res_a), "ww_mutex: trylock takes a free mutex");
	dma_resv_unlock(&res_a);
}

static void test_context_bookkeeping(void)
{
	drmtest_check(younger.stamp > older.stamp, "ww_mutex: a later context has the larger stamp");
	drmtest_check(dma_resv_lock(&res_a, &older) == 0 && older.acquired == 1, "ww_mutex: a context counts the locks it holds");
	drmtest_check(dma_resv_lock(&res_a, &older) == -EALREADY, "ww_mutex: locking again under the same context is -EALREADY");
	drmtest_check(dma_resv_lock(&res_b, &older) == 0 && older.acquired == 2, "ww_mutex: the second lock counts too");
	drmtest_check(res_b.lock.base.owner == lkpi_flow_current(), "ww_mutex: a held mutex records its holder");
	dma_resv_unlock(&res_a);
	drmtest_check(older.acquired == 1, "ww_mutex: unlock gives the count back");
	dma_resv_unlock(&res_b);
	drmtest_check(older.acquired == 0, "ww_mutex: the count is zero after the last unlock");
}

static void test_younger_dies(void)
{
	dma_resv_lock(&res_a, &older);
	dma_resv_lock(&res_c, &younger);
	hook_runs = 0;
	hook_unlocks = &res_a;
	drmtest_on_lock_wait(holder_finishes);
	drmtest_check(dma_resv_lock(&res_a, &younger) == -EDEADLK && hook_runs == 0,
		      "ww_mutex: a younger context that holds a lock dies on an older holder instead of waiting");
	drmtest_check(!dma_resv_is_locked(&res_b) && younger.acquired == 1, "ww_mutex: the refused lock changes nothing");
	release_all();
}

static void test_older_waits(void)
{
	dma_resv_lock(&res_a, &younger);
	dma_resv_lock(&res_c, &older);
	hook_runs = 0;
	hook_unlocks = &res_a;
	drmtest_on_lock_wait(holder_finishes);
	drmtest_check(dma_resv_lock(&res_a, &older) == 0 && hook_runs == 1, "ww_mutex: an older context waits until the younger holder unlocks");
	drmtest_check(older.acquired == 2, "ww_mutex: the lock taken after the wait is counted");
	release_all();
}

static void test_no_locks_never_dies(void)
{
	dma_resv_lock(&res_a, &older);
	hook_runs = 0;
	hook_unlocks = &res_a;
	drmtest_on_lock_wait(holder_finishes);
	drmtest_check(younger.acquired == 0 && dma_resv_lock(&res_a, &younger) == 0 && hook_runs == 1,
		      "ww_mutex: a younger context without other locks waits instead of dying");
	release_all();
}

/* An uninterruptible wait without other locks faults the module instead; that case is in tools/lkpiflow. */
static void test_wait_without_holder_progress(void)
{
	dma_resv_lock(&res_a, NULL);
	drmtest_check(dma_resv_lock_interruptible(&res_a, &older) == -EINTR, "ww_mutex: an interruptible wait nobody can end fails instead of hanging");
	dma_resv_lock(&res_c, &older);
	drmtest_check(dma_resv_lock(&res_a, &older) == -EDEADLK, "ww_mutex: a context that holds locks backs off from such a wait");
	release_all();
}

void test_ww_mutex(void)
{
	dma_resv_init(&res_a);
	dma_resv_init(&res_b);
	dma_resv_init(&res_c);
	ww_acquire_init(&older, &reservation_ww_class);
	ww_acquire_init(&younger, &reservation_ww_class);
	test_plain_locking();
	test_context_bookkeeping();
	test_younger_dies();
	test_older_waits();
	test_no_locks_never_dies();
	test_wait_without_holder_progress();
	drmtest_check(!res_a.lock.base.owner && !res_c.lock.base.owner, "ww_mutex: an unlocked mutex has no holder");
	ww_acquire_fini(&younger);
	ww_acquire_fini(&older);
}
