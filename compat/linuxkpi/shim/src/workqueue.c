// SPDX-License-Identifier: GPL-2.0-only
// Work queues over the flows: every item runs on a stack of its own (flow.c), so it can wait for a lock while the flow that
// started it goes on. A queue is a real identity: flush and destroy touch its own items only.
#include "flow.h"
#include "lkpi_common.h"
#include <linux/timer.h>
#include <linux/workqueue.h>

/* A drain that still finds items after this many rounds is fed by an item that keeps queueing itself. */
#define DRAIN_ROUNDS 10

struct workqueue_struct {
	int max_active; /* 1 = ordered: one item at a time, even while that one waits */
};

/* One item that runs or waits, kept on its flow's own stack. */
struct running_item {
	struct list_head entry;
	struct work_struct *work;
	work_func_t func;
	const struct workqueue_struct *wq;
	struct lkpi_flow *flow;
	const char *name;
	unsigned long long seq;
};

/* What a flush waits for: the items of one queue or one item (NULL: any), queued up to <upto>. Linux does not wait for
 * items queued after the flush began, so one that queues itself again cannot keep it going. */
struct flush_scope {
	const struct workqueue_struct *wq;
	const struct work_struct *work;
	unsigned long long upto;
};

/* The wait for a running item. It is named by flow and sequence: its running_item is gone once it ended. */
struct item_wait {
	struct lkpi_wait wait; /* object: the struct work_struct */
	struct lkpi_flow *flow;
	unsigned long long seq;
};

static struct workqueue_struct wq_system, wq_long, wq_unbound, wq_highpri;
struct workqueue_struct *system_wq = &wq_system;
struct workqueue_struct *system_long_wq = &wq_long;
struct workqueue_struct *system_unbound_wq = &wq_unbound;
struct workqueue_struct *system_highpri_wq = &wq_highpri;

static struct list_head pending = LIST_HEAD_INIT(pending);
static struct list_head running = LIST_HEAD_INIT(running);
static unsigned long long queue_seq;
static unsigned int work_hold;

struct workqueue_struct *alloc_workqueue(const char *fmt, unsigned int flags, int max_active, ...)
{
	struct workqueue_struct *wq = kzalloc(sizeof(*wq), GFP_KERNEL);

	(void)fmt;
	(void)flags;
	if (wq)
		wq->max_active = max_active;
	return wq;
}

bool queue_work(struct workqueue_struct *wq, struct work_struct *work)
{
	if (work->canceling || lkpi_linked(&work->entry))
		return false;
	work->wq = wq;
	work->seq = ++queue_seq;
	list_add_tail(&work->entry, &pending);
	return true;
}

bool queue_work_node(int node, struct workqueue_struct *wq, struct work_struct *work)
{
	(void)node;
	return queue_work(wq, work);
}

bool schedule_work(struct work_struct *work)
{
	return queue_work(system_wq, work);
}

static void delayed_fire(struct timer_list *timer)
{
	struct delayed_work *dwork = container_of(timer, struct delayed_work, timer);

	queue_work(dwork->wq, &dwork->work);
}

bool queue_delayed_work(struct workqueue_struct *wq, struct delayed_work *dwork, unsigned long delay)
{
	if (dwork->work.canceling || lkpi_linked(&dwork->work.entry) || lkpi_linked(&dwork->timer.entry))
		return false;
	dwork->wq = wq;
	if (!delay)
		return queue_work(wq, &dwork->work);
	dwork->timer.function = delayed_fire;
	mod_timer(&dwork->timer, jiffies + delay);
	return true;
}

bool mod_delayed_work(struct workqueue_struct *wq, struct delayed_work *dwork, unsigned long delay)
{
	cancel_delayed_work(dwork);
	return queue_delayed_work(wq, dwork, delay);
}

bool schedule_delayed_work(struct delayed_work *dwork, unsigned long delay)
{
	return queue_delayed_work(system_wq, dwork, delay);
}

bool cancel_work(struct work_struct *work)
{
	bool was_pending = lkpi_linked(&work->entry);

	lkpi_unlink(&work->entry);
	return was_pending;
}

bool cancel_delayed_work(struct delayed_work *dwork)
{
	bool was_pending = lkpi_linked(&dwork->work.entry) || lkpi_linked(&dwork->timer.entry);

	lkpi_unlink(&dwork->work.entry);
	lkpi_unlink(&dwork->timer.entry);
	return was_pending;
}

/* Driver ops hold new items back: in Linux cfg80211 runs them with the wiphy mutex held, which an item takes too. */
void lkpi_work_hold(void)
{
	work_hold++;
}

void lkpi_work_release(void)
{
	if (work_hold)
		work_hold--;
}

static void forget_item(void *arg)
{
	list_del(&((struct running_item *)arg)->entry);
}

static void run_item(void *arg)
{
	struct work_struct *work = arg;
	struct running_item item = { .work = work, .func = work->func, .wq = work->wq, .flow = lkpi_flow_current(),
				     .name = work->name, .seq = work->seq };

	list_add_tail(&item.entry, &running);
	lkpi_flow_on_abandon(forget_item, &item);
	item.func(work); /* may free <work>: only the copies above are used from here on */
	list_del(&item.entry);
}

/* Non-NULL only inside a work item (drivers use it to tell "inside my own worker" from "outside"). */
struct work_struct *current_work(void)
{
	struct running_item *item;

	list_for_each_entry(item, &running, entry)
		if (item->flow == lkpi_flow_current())
			return item->work;
	return NULL;
}

/* The running item <work> has to follow, NULL when it may start: an item never runs twice at once, and an ordered queue
 * runs one item at a time. The function is compared too: a freed item's memory may hold another one by now. */
static struct running_item *in_the_way(const struct work_struct *work)
{
	struct running_item *item;

	list_for_each_entry(item, &running, entry)
		if ((item->work == work && item->func == work->func) || (work->wq->max_active == 1 && item->wq == work->wq))
			return item;
	return NULL;
}

/* False when every stack is taken: the item stays first in line. */
static bool start(struct work_struct *work)
{
	lkpi_unlink(&work->entry);
	if (lkpi_flow_start(run_item, work, work->name))
		return true;
	list_add(&work->entry, &pending);
	return false;
}

static struct work_struct *next_ready_work(void)
{
	struct work_struct *work;

	list_for_each_entry(work, &pending, entry)
		if (!in_the_way(work))
			return work;
	return NULL;
}

/* The scheduling point of deferred work. New items start from the module's own flow only: not inside another flow and not
 * inside a driver op (see lkpi_work_hold). */
void lkpi_work_run(void)
{
	struct work_struct *work;

	if (work_hold || lkpi_flow_is_item())
		return;
	lkpi_flows_resume();
	while ((work = next_ready_work()) != NULL && start(work))
		;
}

static bool in_scope(const struct flush_scope *scope, const struct workqueue_struct *wq, const struct work_struct *work,
		     unsigned long long seq)
{
	return (!scope->wq || scope->wq == wq) && (!scope->work || scope->work == work) && seq <= scope->upto;
}

static struct work_struct *queued_in(const struct flush_scope *scope)
{
	struct work_struct *work;

	list_for_each_entry(work, &pending, entry)
		if (in_scope(scope, work->wq, work, work->seq))
			return work;
	return NULL;
}

/* The caller's own item is left out: waiting for itself would never end. */
static struct running_item *running_in(const struct flush_scope *scope)
{
	struct running_item *item;

	list_for_each_entry(item, &running, entry)
		if (item->flow != lkpi_flow_current() && in_scope(scope, item->wq, item->work, item->seq))
			return item;
	return NULL;
}

static bool item_runs(const struct lkpi_wait *wait)
{
	const struct item_wait *target = container_of(wait, struct item_wait, wait);
	struct running_item *item;

	list_for_each_entry(item, &running, entry)
		if (item->flow == target->flow && item->seq == target->seq)
			return true;
	return false;
}

static struct lkpi_flow *item_flow(const struct lkpi_wait *wait)
{
	return container_of(wait, struct item_wait, wait)->flow;
}

static bool wait_for_item(const struct running_item *item)
{
	const struct item_wait target = { { item_runs, item_flow, item->work, item->name }, item->flow, item->seq };

	if (lkpi_flow_wait(&target.wait))
		return true;
	/* The caller goes on and may free what the item uses: it must never run again, nor hold up its queue. */
	lkpi_flow_abandon(target.flow);
	return false;
}

/* Runs and waits until nothing in <scope> is queued or running; true when there was something to wait for. */
static bool flush(const struct flush_scope *scope)
{
	const struct flush_scope anything = { .upto = ~0ULL };
	struct running_item *blocker;
	struct work_struct *work;
	bool any = false;

	for (;; any = true) {
		work = queued_in(scope);
		blocker = work ? in_the_way(work) : running_in(scope);
		if (work && !blocker) {
			if (start(work))
				continue;
			blocker = running_in(&anything); /* every stack is taken: one of them has to end first */
		}
		if (!blocker || WARN_ON(blocker->flow == lkpi_flow_current()) || !wait_for_item(blocker))
			return any;
	}
}

bool flush_work(struct work_struct *work)
{
	struct flush_scope scope = { .work = work, .upto = queue_seq };

	/* An ordered queue runs in queueing order: flushing one item there flushes everything ahead of it. */
	if (lkpi_linked(&work->entry) && work->wq->max_active == 1)
		scope = (struct flush_scope){ .wq = work->wq, .upto = work->seq };
	return flush(&scope);
}

bool flush_delayed_work(struct delayed_work *dwork)
{
	if (lkpi_linked(&dwork->timer.entry)) {
		lkpi_unlink(&dwork->timer.entry);
		queue_work(dwork->wq, &dwork->work);
	}
	return flush_work(&dwork->work);
}

static bool flush_queue(const struct workqueue_struct *wq)
{
	const struct flush_scope scope = { .wq = wq, .upto = queue_seq };

	return flush(&scope);
}

void flush_workqueue(struct workqueue_struct *wq)
{
	flush_queue(wq);
}

/* Unlike a flush, a drain also waits for what the items queue while it runs. */
void drain_workqueue(struct workqueue_struct *wq)
{
	int round;

	for (round = 0; round < DRAIN_ROUNDS; round++)
		if (!flush_queue(wq))
			return;
	_printk("lkpi: workqueue not drained after %d rounds\n", DRAIN_ROUNDS);
}

/* A running instance that waits for a lock still uses <work>: it has to end before the caller frees anything. */
bool cancel_work_sync(struct work_struct *work)
{
	bool was_pending = cancel_work(work);

	work->canceling++;
	flush_work(work);
	work->canceling--;
	return was_pending;
}

bool cancel_delayed_work_sync(struct delayed_work *dwork)
{
	bool was_pending = cancel_delayed_work(dwork);

	dwork->work.canceling++;
	flush_work(&dwork->work);
	dwork->work.canceling--;
	return was_pending;
}

void destroy_workqueue(struct workqueue_struct *wq)
{
	struct work_struct *work, *next;

	drain_workqueue(wq);
	list_for_each_entry_safe(work, next, &pending, entry)
		if (work->wq == wq)
			lkpi_unlink(&work->entry);
	kfree(wq);
}
