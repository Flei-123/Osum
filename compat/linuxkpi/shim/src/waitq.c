// SPDX-License-Identifier: GPL-2.0-only
// Wait queues of the shared runtime: the entry list, wake-up callbacks (kernel/sched/wait.c) and the hashed bit/var
// wait queues (kernel/sched/wait_bit.c). Nobody sleeps on one: a waiter polls (lkpi_wait_slice) and an interrupt
// handler that calls wake_up() sets the entry's WOKEN flag, which is what the polling loop in wait_woken() looks at.
#include "lkpi_common.h"
#include <linux/sched.h>
#include <linux/wait.h>
#include <linux/bitops.h>

#define VAR_WAIT_TABLE_BITS 6

static wait_queue_head_t var_wait_table[1 << VAR_WAIT_TABLE_BITS];
static bool var_wait_table_ready;

void __init_waitqueue_head(struct wait_queue_head *wq_head, const char *name, struct lock_class_key *key)
{
	(void)name;
	(void)key;
	spin_lock_init(&wq_head->lock);
	INIT_LIST_HEAD(&wq_head->head);
}

void add_wait_queue(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry)
{
	wq_entry->flags &= ~WQ_FLAG_EXCLUSIVE;
	list_add(&wq_entry->entry, &wq_head->head);
}

void add_wait_queue_exclusive(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry)
{
	wq_entry->flags |= WQ_FLAG_EXCLUSIVE;
	list_add_tail(&wq_entry->entry, &wq_head->head);
}

void remove_wait_queue(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry)
{
	(void)wq_head;
	list_del(&wq_entry->entry);
}

void prepare_to_wait(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry, int state)
{
	(void)state;
	wq_entry->flags &= ~WQ_FLAG_EXCLUSIVE;
	if (list_empty(&wq_entry->entry))
		list_add(&wq_entry->entry, &wq_head->head);
}

void finish_wait(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry)
{
	(void)wq_head;
	if (!list_empty(&wq_entry->entry))
		list_del_init(&wq_entry->entry);
}

int default_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key)
{
	(void)wq_entry;
	(void)mode;
	(void)sync;
	(void)key;
	return 1;
}

int woken_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key)
{
	wq_entry->flags |= WQ_FLAG_WOKEN;
	return default_wake_function(wq_entry, mode, sync, key);
}

int autoremove_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key)
{
	int woken = default_wake_function(wq_entry, mode, sync, key);

	if (woken)
		list_del_init(&wq_entry->entry);
	return woken;
}

/* nr_exclusive == 0 wakes every exclusive entry too (wake_up_all); otherwise the walk ends after that many. */
void __wake_up(struct wait_queue_head *wq_head, unsigned int mode, int nr_exclusive, void *key)
{
	struct wait_queue_entry *entry, *next;

	list_for_each_entry_safe(entry, next, &wq_head->head, entry) {
		if (!entry->func(entry, mode, 0, key) || !(entry->flags & WQ_FLAG_EXCLUSIVE))
			continue;
		if (nr_exclusive && !--nr_exclusive)
			break;
	}
}

void wake_up(struct wait_queue_head *wq_head)
{
	__wake_up(wq_head, TASK_NORMAL, 1, NULL);
}

/* Sleeps in slices until an interrupt handler's wake_up() marks the entry or the timeout is spent. */
long wait_woken(struct wait_queue_entry *wq_entry, unsigned int mode, long timeout)
{
	(void)mode;
	while (!(wq_entry->flags & WQ_FLAG_WOKEN) && timeout > 0)
		timeout = lkpi_wait_slice(NULL, timeout);
	wq_entry->flags &= ~WQ_FLAG_WOKEN;
	return timeout;
}

struct wait_queue_head *__var_waitqueue(void *var)
{
	unsigned long slot = ((unsigned long)var >> 4) & ((1UL << VAR_WAIT_TABLE_BITS) - 1);

	if (!var_wait_table_ready) {
		unsigned int i;

		for (i = 0; i < ARRAY_SIZE(var_wait_table); i++)
			init_waitqueue_head(&var_wait_table[i]);
		var_wait_table_ready = true;
	}
	return &var_wait_table[slot];
}

void wake_up_bit(void *word, int bit)
{
	(void)bit;
	wake_up(__var_waitqueue(word));
}

int wait_on_bit(unsigned long *word, int bit, unsigned int mode)
{
	unsigned long until = jiffies + LKPI_WAIT_BUDGET_TICKS;

	(void)mode;
	while (test_bit(bit, word) && time_before(jiffies, until))
		lkpi_wait_slice(__var_waitqueue(word), 1);
	return test_bit(bit, word) ? -EINTR : 0;
}
