/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MUTEX_H
#define LKPI_LINUX_MUTEX_H
#include <linux/kernel.h>
#include <linux/cleanup.h>
#include <linux/atomic.h>
#include <linux/list.h>
#include <linux/lockdep.h>
#include <asm/current.h>
#include <linux/lockdep_types.h>
/* Sleeping locks over the shim's cooperative flows (../../src/lock.c): a held lock parks the waiting work item until the
 * holder, another flow, released it. `owner` is that flow (NULL while free or for readers) and `name` names the lock in a
 * deadlock report. */
struct lkpi_flow;
struct mutex { int locked; struct lkpi_flow *owner; const char *name; };
struct rw_semaphore { int count; struct lkpi_flow *owner; const char *name; };
void __mutex_init(struct mutex *lock, const char *name, struct lock_class_key *key);
void mutex_lock(struct mutex *lock);
int mutex_lock_interruptible(struct mutex *lock);
int mutex_trylock(struct mutex *lock);
void mutex_unlock(struct mutex *lock);
void down_read(struct rw_semaphore *sem);
int down_read_trylock(struct rw_semaphore *sem);
void up_read(struct rw_semaphore *sem);
void down_write(struct rw_semaphore *sem);
void up_write(struct rw_semaphore *sem);
#define DECLARE_RWSEM(sem) struct rw_semaphore sem = { .name = #sem }
#define __MUTEX_INITIALIZER(lockname) { .name = #lockname }
#define DEFINE_MUTEX(x) struct mutex x = __MUTEX_INITIALIZER(x)
#define mutex_init(m) __mutex_init((m), #m, NULL)
#define mutex_is_locked(m) ((m)->locked)
/* Without lockdep Linux drops the nesting class too. */
#define mutex_lock_nested(m, subclass) mutex_lock(m)
#define mutex_lock_nest_lock(m, nest) mutex_lock(m)
#define mutex_lock_interruptible_nested(m, subclass) mutex_lock_interruptible(m)
#define mutex_destroy(m) do { } while (0)
#define init_rwsem(s) do { *(s) = (struct rw_semaphore){ .name = #s }; } while (0)
/* Waiting flows do not queue up on a rwsem, so a holder cannot see that somebody waits for it. */
static inline int rwsem_is_contended(struct rw_semaphore *sem) { (void)sem; return 0; }
DEFINE_GUARD(mutex, struct mutex *, mutex_lock(_T), mutex_unlock(_T))
/* kernel/locking/mutex.c: true with the mutex held exactly when the count reached zero. */
static inline int atomic_dec_and_mutex_lock(atomic_t *cnt, struct mutex *lock)
{
	if (atomic_add_unless(cnt, -1, 1))
		return 0;
	mutex_lock(lock);
	if (atomic_dec_and_test(cnt))
		return 1;
	mutex_unlock(lock);
	return 0;
}
#endif
