// SPDX-License-Identifier: GPL-2.0-only
// ww_mutex of the serialized shim runtime: the wait-die rules of kernel/locking/ww_mutex.h (the older context waits, a
// younger one that already holds locks gets -EDEADLK, the same context twice gets -EALREADY) on the shim's flag mutex.
#include "../src/lkpi_common.h"
#include <linux/ww_mutex.h>
#include <linux/errno.h>
#include <osum/drmrt.h>

/* Bound of the wait loop: a hook that does not release the lock in this many calls is a deadlock, not a slow holder. */
#define WW_WAIT_ROUNDS 64

void (*lkpi_ww_wait_hook)(void);

void __mutex_init(struct mutex *lock, const char *name, struct lock_class_key *key)
{
	(void)name;
	(void)key;
	lock->locked = 0;
}

/* Smaller stamp = older context (stamps come from an increasing counter, so they never tie). */
static bool holder_is_older(const struct ww_mutex *lock, const struct ww_acquire_ctx *ctx)
{
	return lock->ctx && (long)(lock->ctx->stamp - ctx->stamp) < 0;
}

static void take(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	lock->base.locked = 1;
	lkpi_delay_locks_add(1);
	if (ctx) {
		lock->ctx = ctx;
		ctx->acquired++;
	}
}

/*
 * Waiting means sleeping until the holder unlocks. The shim runs one flow of control, so a holder that is not on this
 * stack can only finish through the hook; without a hook the wait would never end and fails like a deadlock instead.
 */
static bool wait_for_holder(struct ww_mutex *lock)
{
	int round;

	for (round = 0; round < WW_WAIT_ROUNDS && lock->base.locked; round++) {
		if (!lkpi_ww_wait_hook)
			break;
		lkpi_ww_wait_hook();
	}
	return !lock->base.locked;
}

int ww_mutex_lock(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	if (ctx && lock->ctx == ctx)
		return -EALREADY;
	if (lock->base.locked) {
		/* A context without other locks cannot be part of a cycle, so only one that holds some dies. */
		if (ctx && ctx->acquired && holder_is_older(lock, ctx))
			return -EDEADLK;
		if (!wait_for_holder(lock)) {
			WARN_ON(1);
			return -EDEADLK;
		}
	}
	take(lock, ctx);
	return 0;
}

int ww_mutex_lock_interruptible(struct ww_mutex *lock, struct ww_acquire_ctx *ctx)
{
	return ww_mutex_lock(lock, ctx);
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
	if (lock->base.locked)
		lkpi_delay_locks_add(-1);
	if (lock->ctx) {
		if (lock->ctx->acquired)
			lock->ctx->acquired--;
		lock->ctx = NULL;
	}
	lock->base.locked = 0;
}
