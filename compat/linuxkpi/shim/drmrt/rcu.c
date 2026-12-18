// SPDX-License-Identifier: GPL-2.0-only
// RCU of the serialized shim runtime: there is no other reader, so a grace period is "any point after the caller left its
// own read-side section". Callbacks are queued and run at the next synchronize_rcu()/rcu_barrier() (the module's idle
// path calls lkpi_rcu_flush()), never inside call_rcu(): the updater may still use the object in its own section.
#include <linux/rcupdate.h>
#include <linux/srcu.h>
#include <osum/drmrt.h>

static struct rcu_head *queue_head;
static struct rcu_head **queue_tail = &queue_head;

void call_rcu(struct rcu_head *head, void (*func)(struct rcu_head *))
{
	head->func = func;
	head->next = NULL;
	*queue_tail = head;
	queue_tail = &head->next;
}

/* Callbacks may queue more callbacks (a freed node frees its parent): run until the queue stays empty. */
void lkpi_rcu_flush(void)
{
	while (queue_head) {
		struct rcu_head *head = queue_head;

		queue_head = head->next;
		if (!queue_head)
			queue_tail = &queue_head;
		head->func(head);
	}
}

/* Grace periods are counted so a cookie taken now can be checked later (get_state/poll_state/cond_synchronize). */
static unsigned long grace_periods_done;

void synchronize_rcu(void)
{
	lkpi_rcu_flush();
	grace_periods_done++;
}

void synchronize_rcu_expedited(void)
{
	synchronize_rcu();
}

unsigned long get_state_synchronize_rcu(void)
{
	return grace_periods_done + 1;
}

bool poll_state_synchronize_rcu(unsigned long cookie)
{
	return grace_periods_done >= cookie;
}

void cond_synchronize_rcu(unsigned long cookie)
{
	if (!poll_state_synchronize_rcu(cookie))
		synchronize_rcu();
}

/* Sleepable RCU keeps no state of its own on one CPU: a reader marker costs nothing and its grace period is synchronize_rcu(). */
int init_srcu_struct(struct srcu_struct *ssp)
{
	(void)ssp;
	return 0;
}

void cleanup_srcu_struct(struct srcu_struct *ssp)
{
	(void)ssp;
}

void rcu_barrier(void)
{
	lkpi_rcu_flush();
}
