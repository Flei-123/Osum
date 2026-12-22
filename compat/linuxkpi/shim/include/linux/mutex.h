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
struct mutex { int locked; };
void __mutex_init(struct mutex *lock, const char *name, struct lock_class_key *key);
struct rw_semaphore { int count; };
#define DECLARE_RWSEM(name) struct rw_semaphore name = { 0 }
#define __MUTEX_INITIALIZER(lockname) { 0 }
#define DEFINE_MUTEX(x) struct mutex x = __MUTEX_INITIALIZER(x)
#define mutex_init(m) do { (m)->locked = 0; } while (0)
#define mutex_lock(m) do { (m)->locked = 1; } while (0)
#define mutex_unlock(m) do { (m)->locked = 0; } while (0)
#define mutex_trylock(m) ((m)->locked ? 0 : ((m)->locked = 1))
#define mutex_is_locked(m) ((m)->locked)
#define mutex_lock_interruptible(m) ({ (m)->locked = 1; 0; })
/* Without lockdep Linux drops the nesting class too. */
#define mutex_lock_nested(m, subclass) mutex_lock(m)
#define mutex_lock_nest_lock(m, nest) mutex_lock(m)
#define mutex_lock_interruptible_nested(m, subclass) mutex_lock_interruptible(m)
#define mutex_destroy(m) do { } while (0)
#define init_rwsem(s) do { (s)->count = 0; } while (0)
#define down_read(s) do { (s)->count++; } while (0)
#define up_read(s) do { (s)->count--; } while (0)
#define down_write(s) do { (s)->count = -1; } while (0)
#define up_write(s) do { (s)->count = 0; } while (0)
static inline int down_read_trylock(struct rw_semaphore *sem)
{
	if (sem->count < 0)
		return 0;
	sem->count++;
	return 1;
}
/* Serialized single-stack shim: there is never a competing waiter on a rwsem. */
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
