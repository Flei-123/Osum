// SPDX-License-Identifier: GPL-2.0-only
// ww_mutex over the flows: the wait-die rules of kernel/locking/ww_mutex.h (the older context waits, a younger one that
// already holds locks gets -EDEADLK, the same context twice gets -EALREADY) on the shim's mutex.
#include "../src/flow.h"
#include "../src/lkpi_common.h"
#include <linux/ww_mutex.h>
#include <linux/errno.h>

struct ww_wait {
	struct lkpi_wait wait; /* object: the struct ww_mutex */
	const struct ww_acquire_ctx *ctx;
};

/* Smaller stamp = older context (stamps come from an increasing counter, so they never tie). */
static bool holder_is_older(const struct ww_mutex *lock, const struct ww_acquire_ctx *ctx)
{
	return lock->ctx && (long)(lock->ctx->stamp - ctx->stamp) < 0;
}

/* A context without other locks cannot be part of a cycle, so only one that holds some dies. */
static bool must_die(const struct ww_mutex *lock, const struct ww_acquire_ctx *ctx)
{
	return ctx && ctx->acquired && holder_is_older(lock, ctx);
}

/* A waiter whose holder turned older meanwhile has to wake up and die, so the wait ends then, too. */
static bool ww_busy(const struct lkpi_wait *wait)
{
	const struct ww_wait *ww = container_of(wait, struct ww_wait, wait);
	const struct ww_mutex *lock = wait->object;

	return lock->base.locked && !must_die(lock, ww->ctx);
}

static struct lkpi_flow *ww_owner(const struct lkpi_wait *wait)
{
	return ((const struct ww_mutex *)wait->object)->base.owner;
}

static void take(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	lock->base.locked = 1;
	lock->base.owner = lkpi_flow_current();
	if (ctx) {
		lock->ctx = ctx;
		ctx->acquired++;
	}
}

/* -EDEADLK tells a context that holds locks to back off, also when the holder can never finish while it keeps them.
 * -EINTR: a caller without other locks can never get this one (the log names the holder). */
static int acquire(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	const struct ww_wait ww = { { ww_busy, ww_owner, lock, lock->base.name }, ctx };

	if (ctx && lock->ctx == ctx)
		return -EALREADY;
	while (lock->base.locked) {
		if (must_die(lock, ctx))
			return -EDEADLK;
		if (!lkpi_flow_wait(&ww.wait))
			return ctx && ctx->acquired ? -EDEADLK : -EINTR;
	}
	take(lock, ctx);
	return 0;
}

int ww_mutex_lock(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	int ret = acquire(lock, ctx);

	/* ww_mutex_lock_slow() ignores the result: returning without the lock would corrupt the caller's lock lists. */
	if (ret == -EINTR)
		lkpi_halt(__FILE__, __LINE__);
	return ret;
}

int ww_mutex_lock_interruptible(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	return acquire(lock, ctx);
}

int ww_mutex_trylock(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	if (lock->base.locked)
		return 0;
	take(lock, ctx);
	return 1;
}

void ww_mutex_unlock(struct ww_mutex *lock)
{
	if (lock->ctx) {
		if (lock->ctx->acquired)
			lock->ctx->acquired--;
		lock->ctx = NULL;
	}
	lock->base.locked = 0;
	lock->base.owner = NULL;
}
