// SPDX-License-Identifier: GPL-2.0-only
// The sleeping locks of Linux (mutex, rw_semaphore, semaphore) over the flows: a held lock parks the waiting item, the
// module's flow runs the holder meanwhile. A lock call without an error return cannot go on after a deadlock: it faults
// the module (lkpi_halt), which the kernel turns into a failed call.
#include "flow.h"
#include "lkpi_common.h"
#include <linux/errno.h>
#include <linux/mutex.h>
#include <linux/semaphore.h>

static bool mutex_busy(const struct lkpi_wait *wait)
{
	return ((const struct mutex *)wait->object)->locked;
}

static struct lkpi_flow *mutex_owner(const struct lkpi_wait *wait)
{
	return ((const struct mutex *)wait->object)->owner;
}

/* False: the lock can never become free (the log names it). */
static bool wait_unlocked(struct mutex *lock)
{
	const struct lkpi_wait wait = { mutex_busy, mutex_owner, lock, lock->name };

	return !lock->locked || lkpi_flow_wait(&wait);
}

static void take(struct mutex *lock)
{
	lock->locked = 1;
	lock->owner = lkpi_flow_current();
}

void __mutex_init(struct mutex *lock, const char *name, struct lock_class_key *key)
{
	(void)key;
	*lock = (struct mutex){ .name = name };
}

void mutex_lock(struct mutex *lock)
{
	if (!wait_unlocked(lock))
		lkpi_halt(__FILE__, __LINE__);
	take(lock);
}

int mutex_lock_interruptible(struct mutex *lock)
{
	if (!wait_unlocked(lock))
		return -EINTR;
	take(lock);
	return 0;
}

int mutex_trylock(struct mutex *lock)
{
	if (lock->locked)
		return 0;
	take(lock);
	return 1;
}

void mutex_unlock(struct mutex *lock)
{
	lock->locked = 0;
	lock->owner = NULL;
}

static bool rwsem_written(const struct lkpi_wait *wait)
{
	return ((const struct rw_semaphore *)wait->object)->count < 0;
}

static bool rwsem_held(const struct lkpi_wait *wait)
{
	return ((const struct rw_semaphore *)wait->object)->count != 0;
}

/* Only a writer is tracked: readers are anonymous, so a wait for them ends by the budget, not as a cycle. */
static struct lkpi_flow *rwsem_writer(const struct lkpi_wait *wait)
{
	return ((const struct rw_semaphore *)wait->object)->owner;
}

static void rwsem_wait(struct rw_semaphore *sem, bool (*blocked)(const struct lkpi_wait *))
{
	const struct lkpi_wait wait = { blocked, rwsem_writer, sem, sem->name };

	if (blocked(&wait) && !lkpi_flow_wait(&wait))
		lkpi_halt(__FILE__, __LINE__);
}

void down_read(struct rw_semaphore *sem)
{
	rwsem_wait(sem, rwsem_written);
	sem->count++;
}

int down_read_trylock(struct rw_semaphore *sem)
{
	if (sem->count < 0)
		return 0;
	sem->count++;
	return 1;
}

void up_read(struct rw_semaphore *sem)
{
	sem->count--;
}

void down_write(struct rw_semaphore *sem)
{
	rwsem_wait(sem, rwsem_held);
	sem->count = -1;
	sem->owner = lkpi_flow_current();
}

void up_write(struct rw_semaphore *sem)
{
	sem->count = 0;
	sem->owner = NULL;
}

static bool semaphore_empty(const struct lkpi_wait *wait)
{
	return !((const struct semaphore *)wait->object)->count;
}

static struct lkpi_flow *semaphore_holder(const struct lkpi_wait *wait)
{
	return NULL;
}

void down(struct semaphore *sem)
{
	const struct lkpi_wait wait = { semaphore_empty, semaphore_holder, sem, "semaphore" };

	if (!sem->count && !lkpi_flow_wait(&wait))
		lkpi_halt(__FILE__, __LINE__);
	sem->count--;
}
