// SPDX-License-Identifier: GPL-2.0-only
// Sleeping locks across flows: a held lock parks the waiting item and nothing else; a wait that can never end is
// reported with the lock and its holder. The *_halts cases end in the fault the kernel unwinds (the gate expects SIGILL).
#include <linux/errno.h>
#include <linux/jiffies.h>
#include <linux/mutex.h>
#include <linux/semaphore.h>
#include "flowtest.h"

static DEFINE_MUTEX(first);
static DEFINE_MUTEX(second);
static DECLARE_RWSEM(table);
static struct semaphore tokens;
static struct work_struct blocked_item, free_item;
static unsigned int blocked_done, free_done;

static void blocked_work(struct work_struct *work)
{
	mutex_lock(&first);
	blocked_done++;
	mutex_unlock(&first);
}

static void free_work(struct work_struct *work)
{
	free_done++;
}

void case_mutex_parks_only_the_waiter(void)
{
	INIT_WORK(&blocked_item, blocked_work);
	INIT_WORK(&free_item, free_work);
	mutex_lock(&first);
	schedule_work(&blocked_item);
	schedule_work(&free_item);
	flow_settle();
	flow_check(!blocked_done, "mutex: an item that wants a held mutex does not get past it");
	flow_check(free_done == 1, "mutex: the items behind a waiting one still run");
	mutex_unlock(&first);
	flow_settle();
	flow_check(blocked_done == 1 && !mutex_is_locked(&first), "mutex: the waiting item runs once the mutex is free");
	flow_check(!flow_log_has("deadlock"), "mutex: an ordinary wait is not reported");
}

/* The item holds `second` and waits for `first`, which the module's flow holds while it wants `second`. */
static void hold_second_work(struct work_struct *work)
{
	mutex_lock(&second);
	mutex_lock(&first);
	blocked_done++;
	mutex_unlock(&first);
	mutex_unlock(&second);
}

static void start_cycle(void)
{
	mutex_init(&second);
	INIT_WORK(&blocked_item, hold_second_work);
	mutex_lock(&first);
	schedule_work(&blocked_item);
	flow_settle();
}

void case_mutex_cycle_halts(void)
{
	start_cycle();
	mutex_lock(&second);
	flow_check(false, "mutex cycle: an uninterruptible lock that can never be taken must not return");
}

void case_mutex_cycle_interruptible(void)
{
	unsigned long started;

	start_cycle();
	started = jiffies;
	flow_check(mutex_lock_interruptible(&second) == -EINTR, "mutex cycle: the interruptible lock returns -EINTR");
	flow_check(time_before(jiffies, started + HZ), "mutex cycle: found at once, not after the budget");
	flow_check(flow_log_has("lkpi: deadlock: module call waits for &second"), "mutex cycle: the report names the lock");
	flow_check(flow_log_has("held by hold_second_work"), "mutex cycle: the report names the holder");
	mutex_unlock(&first);
	flow_settle();
	flow_check(blocked_done == 1 && !mutex_is_locked(&second), "mutex cycle: the holder goes on once the caller backed off");
}

void case_mutex_recursion_halts(void)
{
	mutex_lock(&first);
	mutex_lock(&first);
	flow_check(false, "mutex recursion: locking a held mutex again must not return");
}

static void write_table_work(struct work_struct *work)
{
	down_write(&table);
	blocked_done++;
	up_write(&table);
}

static void take_token_work(struct work_struct *work)
{
	down(&tokens);
	free_done++;
}

void case_rwsem_and_semaphore(void)
{
	sema_init(&tokens, 0);
	INIT_WORK(&blocked_item, write_table_work);
	INIT_WORK(&free_item, take_token_work);
	down_read(&table);
	schedule_work(&blocked_item);
	schedule_work(&free_item);
	flow_settle();
	flow_check(!blocked_done && !free_done, "rwsem, semaphore: a writer waits for a reader, down() for a token");
	up_read(&table);
	up(&tokens);
	flow_settle();
	flow_check(blocked_done == 1 && free_done == 1, "rwsem, semaphore: both go on after the release");
	flow_check(down_read_trylock(&table), "rwsem: the writer released the lock");
	up_read(&table);
	down_write(&table);
	flow_check(!down_read_trylock(&table), "rwsem: a held writer refuses a reader's trylock");
}

/* Nobody ever releases a token: the flush has to end anyway, and only report it once. */
void case_endless_wait_ends(void)
{
	sema_init(&tokens, 0);
	INIT_WORK(&free_item, take_token_work);
	schedule_work(&free_item);
	flush_work(&free_item);
	flow_check(flow_log_has("lkpi: deadlock: module call waits for take_token_work"), "budget: the endless flush is reported");
	flow_check(flow_log_has("take_token_work waits for semaphore"), "budget: the item's own wait is reported");
	flow_check(!free_done, "budget: the dropped item did not get past the semaphore");
	up(&tokens);
	flow_settle();
	flow_check(!free_done, "budget: a dropped item never runs again");
	flow_check(!flush_work(&free_item), "budget: nothing is left to wait for");
}
