// SPDX-License-Identifier: GPL-2.0-only
// RCU of the serialized shim runtime: there is no other reader, so a grace period is "any point after the caller left its
// own read-side section". Callbacks are queued and run at the next synchronize_rcu()/rcu_barrier() (the module's idle
// path calls lkpi_rcu_flush()), never inside call_rcu(): the updater may still use the object in its own section.
#include <linux/rcupdate.h>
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

void synchronize_rcu(void)
{
	lkpi_rcu_flush();
}

void rcu_barrier(void)
{
	lkpi_rcu_flush();
}
