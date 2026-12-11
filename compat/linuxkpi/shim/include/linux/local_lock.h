/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_LOCAL_LOCK_H
#define LKPI_LINUX_LOCAL_LOCK_H
#include <linux/spinlock.h>
#include <linux/preempt.h>
typedef struct { int unused; } local_lock_t;
#define INIT_LOCAL_LOCK(name) { 0 }
#define local_lock_init(l) do { } while (0)
#define local_lock(l) preempt_disable()
#define local_unlock(l) preempt_enable()
#define local_lock_irqsave(l, flags) do { (flags) = 0; preempt_disable(); } while (0)
#define local_unlock_irqrestore(l, flags) do { (void)(flags); preempt_enable(); } while (0)
#endif
