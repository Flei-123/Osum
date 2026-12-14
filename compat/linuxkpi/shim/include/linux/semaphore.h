/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SEMAPHORE_H
#define LKPI_LINUX_SEMAPHORE_H
#include <linux/spinlock.h>
struct semaphore { spinlock_t lock; unsigned int count; };
#define sema_init(sem, val) do { (sem)->count = (val); spin_lock_init(&(sem)->lock); } while (0)
/* Single-stack shim: count tracks acquisitions; down_trylock returns 0 on success and 1 when unavailable (Linux ABI). */
static inline void down(struct semaphore *sem) { if (sem->count > 0) sem->count--; }
static inline int down_trylock(struct semaphore *sem)
{
	if (sem->count == 0)
		return 1;
	sem->count--;
	return 0;
}
static inline void up(struct semaphore *sem) { sem->count++; }
#endif
