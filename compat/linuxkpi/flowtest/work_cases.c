// SPDX-License-Identifier: GPL-2.0-only
// Work queue rules that hold while an item waits for a lock: ordered queues and one-instance-at-a-time, cancel_work_sync,
// flush and drain, completions signalled by a waiting item, and the drain of a module without a periodic tick.
#include <linux/completion.h>
#include <linux/jiffies.h>
#include <linux/kthread.h>
#include <linux/mutex.h>
#include "../shim/src/flow.h"
#include "flowtest.h"

static DEFINE_MUTEX(gate);
static struct workqueue_struct *ordered;
static struct work_struct first_item, second_item, waker_item;
static struct completion woken;
static unsigned int order[8], order_len;
static unsigned int inside, deepest, runs;

static void gated_work(struct work_struct *work)
{
	inside++;
	deepest = max(deepest, inside);
	mutex_lock(&gate);
	order[order_len++] = work == &first_item ? 1 : 2;
	runs++;
	mutex_unlock(&gate);
	inside--;
}

static void plain_work(struct work_struct *work)
{
	order[order_len++] = 2;
}

void case_ordered_queue(void)
{
	ordered = alloc_ordered_workqueue("ordered", 0);
	INIT_WORK(&first_item, gated_work);
	INIT_WORK(&second_item, plain_work);
	mutex_lock(&gate);
	queue_work(ordered, &first_item);
	queue_work(ordered, &second_item);
	flow_settle();
	flow_check(!order_len, "ordered: the next item does not overtake a waiting one");
	mutex_unlock(&gate);
	flush_work(&second_item);
	flow_check(order_len == 2 && order[0] == 1 && order[1] == 2, "ordered: flushing an item runs those ahead of it first");
	destroy_workqueue(ordered);
}

void case_one_instance_at_a_time(void)
{
	INIT_WORK(&first_item, gated_work);
	mutex_lock(&gate);
	schedule_work(&first_item);
	flow_settle();
	schedule_work(&first_item);
	flow_settle();
	flow_check(deepest == 1 && work_pending(&first_item), "reentrancy: a requeued item waits for its running instance");
	mutex_unlock(&gate);
	flush_work(&first_item);
	flow_check(runs == 2 && deepest == 1, "reentrancy: it then runs a second time, never twice at once");
}

static void requeueing_work(struct work_struct *work)
{
	mutex_lock(&gate);
	runs++;
	schedule_work(work);
	mutex_unlock(&gate);
}

void case_cancel_waits_for_the_instance(void)
{
	INIT_WORK(&first_item, requeueing_work);
	mutex_lock(&gate);
	schedule_work(&first_item);
	flow_settle();
	mutex_unlock(&gate);
	cancel_work_sync(&first_item);
	flow_check(runs == 1, "cancel: returns only after the waiting instance finished");
	flow_check(!work_pending(&first_item), "cancel: the instance could not queue itself again");
	flow_check(schedule_work(&first_item) && cancel_work(&first_item), "cancel: the item can be queued again afterwards");
}

/* cancel_work_sync() under the lock the item waits for: a deadlock in Linux, too. */
void case_cancel_deadlock_drops_the_item(void)
{
	INIT_WORK(&first_item, gated_work);
	mutex_lock(&gate);
	schedule_work(&first_item);
	flow_settle();
	cancel_work_sync(&first_item);
	flow_check(flow_log_has("lkpi: deadlock: module call waits for gated_work"), "cancel: the deadlock is reported");
	mutex_unlock(&gate);
	flow_settle();
	flow_check(!runs, "cancel: the dropped instance never runs on");
	schedule_work(&first_item);
	flush_work(&first_item);
	flow_check(runs == 1, "cancel: the work can run again, the dropped instance does not hold it up");
}

static void waker_work(struct work_struct *work)
{
	mutex_lock(&gate);
	complete(&woken);
	mutex_unlock(&gate);
}

static void sleeper_work(struct work_struct *work)
{
	runs = wait_for_completion_timeout(&woken, HZ) > 0;
}

/* An item that waits for a completion has to let a parked item finish, which signals it. */
void case_item_wait_resumes_parked_items(void)
{
	init_completion(&woken);
	INIT_WORK(&waker_item, waker_work);
	INIT_WORK(&first_item, sleeper_work);
	mutex_lock(&gate);
	schedule_work(&waker_item);
	flow_settle();
	mutex_unlock(&gate);
	schedule_work(&first_item);
	flush_work(&first_item);
	flow_check(runs == 1, "completion: the sleeping item sees the wake-up of the item that was waiting");
}

void case_destroy_drains(void)
{
	ordered = alloc_workqueue("drained", 0, 0);
	INIT_WORK(&first_item, gated_work);
	mutex_lock(&gate);
	queue_work(ordered, &first_item);
	flow_settle();
	mutex_unlock(&gate);
	destroy_workqueue(ordered);
	flow_check(runs == 1 && !mutex_is_locked(&gate), "destroy: the waiting item of the queue finishes first");
}

void case_drain_finishes_parked_work(void)
{
	INIT_WORK(&first_item, gated_work);
	mutex_lock(&gate);
	schedule_work(&first_item);
	flow_settle();
	mutex_unlock(&gate);
	lkpi_flows_drain();
	flow_check(runs == 1, "drain: a module call without a later tick finishes what waited for a lock");
	flow_check(!flow_log_has("deadlock"), "drain: nothing is reported");
}

static struct kthread_worker *worker;
static struct kthread_work job;

static void gated_job(struct kthread_work *work)
{
	mutex_lock(&gate);
	runs++;
	mutex_unlock(&gate);
}

void case_kthread_work_that_waits(void)
{
	worker = kthread_create_worker(0, "flow");
	kthread_init_work(&job, gated_job);
	mutex_lock(&gate);
	kthread_queue_work(worker, &job);
	flow_settle();
	mutex_unlock(&gate);
	kthread_flush_work(&job);
	flow_check(runs == 1, "kthread: flush waits for a work that waited for a lock");
	mutex_lock(&gate);
	kthread_queue_work(worker, &job);
	flow_settle();
	mutex_unlock(&gate);
	kthread_cancel_work_sync(&job);
	flow_check(runs == 2 && !mutex_is_locked(&gate), "kthread: cancel_sync returns after the running work finished");
}
