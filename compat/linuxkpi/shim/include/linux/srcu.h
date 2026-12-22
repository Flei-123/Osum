/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SRCU_H
#define LKPI_LINUX_SRCU_H
#include <linux/rcupdate.h>
/* Sleepable RCU degenerates to plain RCU on one CPU: the read side is a marker, the grace period is synchronize_rcu(). */
struct srcu_struct { int unused; };
#define DEFINE_SRCU(name) struct srcu_struct name
#define DEFINE_STATIC_SRCU(name) static struct srcu_struct name
#define srcu_read_lock(ssp) ((void)(ssp), 0)
#define srcu_read_unlock(ssp, idx) do { (void)(ssp); (void)(idx); } while (0)
#define synchronize_srcu(ssp) synchronize_rcu()
#define synchronize_srcu_expedited(ssp) synchronize_rcu()
int init_srcu_struct(struct srcu_struct *ssp);
void cleanup_srcu_struct(struct srcu_struct *ssp);
#endif
