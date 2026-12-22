#include "lkpi_common.h"
#include <linux/completion.h>
#include <linux/cpu.h>
#include <linux/sched.h>
#include <linux/timer.h>
#include <linux/wait.h>
#include <linux/workqueue.h>

struct workqueue_struct { int unused; };

static struct workqueue_struct wq_system, wq_long, wq_unbound, wq_highpri;
struct workqueue_struct *system_wq = &wq_system;
struct workqueue_struct *system_long_wq = &wq_long;
struct workqueue_struct *system_unbound_wq = &wq_unbound;
struct workqueue_struct *system_highpri_wq = &wq_highpri;

static struct list_head pending = LIST_HEAD_INIT(pending);
static struct list_head armed = LIST_HEAD_INIT(armed);

static bool linked(const struct list_head *entry)
{
	return entry->next && entry->next != entry;
}

static void unlink(struct list_head *entry)
{
	if (linked(entry))
		list_del_init(entry);
}

struct workqueue_struct *alloc_workqueue(const char *fmt, unsigned int flags, int max_active, ...)
{
	(void)fmt;
	(void)flags;
	(void)max_active;
	return kzalloc(sizeof(struct workqueue_struct), GFP_KERNEL);
}

void destroy_workqueue(struct workqueue_struct *wq)
{
	flush_workqueue(wq);
	kfree(wq);
}

bool queue_work(struct workqueue_struct *wq, struct work_struct *work)
{
	if (linked(&work->entry))
		return false;
	work->wq = wq;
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
	if (linked(&dwork->work.entry) || linked(&dwork->timer.entry))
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
	bool was_pending = linked(&work->entry);

	unlink(&work->entry);
	return was_pending;
}

/* Nothing runs concurrently with the caller (one polled stack), so there is nothing to wait for: sync == plain. */
bool cancel_work_sync(struct work_struct *work)
{
	return cancel_work(work);
}

bool cancel_delayed_work(struct delayed_work *dwork)
{
	bool was_pending = linked(&dwork->work.entry) || linked(&dwork->timer.entry);

	unlink(&dwork->work.entry);
	unlink(&dwork->timer.entry);
	return was_pending;
}

bool cancel_delayed_work_sync(struct delayed_work *dwork)
{
	return cancel_delayed_work(dwork);
}

/* Linux runs work items on kworker threads and serializes them against the driver's op paths with mvm->mutex and the
 * like. The shim has one stack: an item started from inside the sleep of another context (a hcmd wait, msleep) would
 * overlap it, and iwlmvm would send a synchronous command while another one is on the wire ("SCAN_CFG_CMD: a command
 * is already active"). So items start only at the top level: never inside a driver op (lkpi_work_hold) and never
 * inside another item. Explicit flush_work/flush_workqueue still run what the driver asks for. */
static unsigned int work_hold;

void lkpi_work_hold(void)
{
	work_hold++;
}

void lkpi_work_release(void)
{
	if (work_hold)
		work_hold--;
}

static struct work_struct *running_work;

static void run_work(struct work_struct *work)
{
	struct work_struct *outer = running_work;

	unlink(&work->entry);
	lkpi_work_hold();
	running_work = work;
	work->func(work);
	running_work = outer;
	lkpi_work_release();
}

/* Non-NULL only while a work item of the shim queue runs (drivers use it to tell "inside my own worker" from "outside"). */
struct work_struct *current_work(void)
{
	return running_work;
}

bool flush_work(struct work_struct *work)
{
	if (!linked(&work->entry))
		return false;
	run_work(work);
	return true;
}

bool flush_delayed_work(struct delayed_work *dwork)
{
	if (linked(&dwork->timer.entry)) {
		unlink(&dwork->timer.entry);
		queue_work(dwork->wq, &dwork->work);
	}
	return flush_work(&dwork->work);
}

void flush_workqueue(struct workqueue_struct *wq)
{
	(void)wq;
	while (linked(&pending))
		run_work(list_first_entry(&pending, struct work_struct, entry));
}

int mod_timer(struct timer_list *timer, unsigned long expires)
{
	int was_pending = linked(&timer->entry);

	unlink(&timer->entry);
	timer->expires = expires;
	list_add_tail(&timer->entry, &armed);
	return was_pending;
}

int del_timer(struct timer_list *timer)
{
	int was_pending = linked(&timer->entry);

	unlink(&timer->entry);
	return was_pending;
}

int del_timer_sync(struct timer_list *timer)
{
	return del_timer(timer);
}

int timer_shutdown_sync(struct timer_list *timer)
{
	int was_pending = del_timer_sync(timer);

	timer->function = NULL;
	return was_pending;
}

int timer_pending(const struct timer_list *timer)
{
	return linked(&timer->entry);
}

void lkpi_timers_run(unsigned long now)
{
	struct timer_list *timer, *next;

	jiffies = now;
	jiffies_64 = now;
	list_for_each_entry_safe(timer, next, &armed, entry) {
		if (time_after(timer->expires, now))
			continue;
		unlink(&timer->entry);
		timer->function(timer);
	}
}

void lkpi_work_run(void)
{
	if (work_hold)
		return;
	flush_workqueue(NULL);
}

long lkpi_wait_slice(wait_queue_head_t *q, long timeout)
{
	unsigned long started = jiffies;
	unsigned long spent;

	(void)q;
	lkpi_time_sleep_ns(LKPI_NS_PER_JIFFY);
	lkpi_irq_poll();
	lkpi_softirq_run();
	spent = jiffies - started;
	if (!spent)
		spent = 1;
	return timeout > (long)spent ? timeout - (long)spent : 0;
}

void wait_for_completion(struct completion *c)
{
	unsigned long until = jiffies + LKPI_WAIT_BUDGET_TICKS;

	while (!c->done && time_before(jiffies, until))
		lkpi_wait_slice(&c->wait, 1);
	if (c->done && c->done != ~0U / 2)
		c->done--;
}

unsigned long wait_for_completion_timeout(struct completion *c, unsigned long timeout)
{
	long left = (long)timeout;

	while (!c->done && left > 0)
		left = lkpi_wait_slice(&c->wait, left);
	if (!c->done)
		return 0;
	if (c->done != ~0U / 2)
		c->done--;
	return left > 0 ? (unsigned long)left : 1;
}

bool try_wait_for_completion(struct completion *c)
{
	if (!c->done)
		return false;
	if (c->done != ~0U / 2)
		c->done--;
	return true;
}

/* No signals reach a polled stack; a wait that outlives the shim's budget is reported like an interrupted one. */
int wait_for_completion_interruptible(struct completion *c)
{
	unsigned long until = jiffies + LKPI_WAIT_BUDGET_TICKS;

	while (!c->done && time_before(jiffies, until))
		lkpi_wait_slice(&c->wait, 1);
	return try_wait_for_completion(c) ? 0 : -ERESTARTSYS;
}

long wait_for_completion_interruptible_timeout(struct completion *c, unsigned long timeout)
{
	return (long)wait_for_completion_timeout(c, timeout);
}

void complete(struct completion *c)
{
	c->done++;
	wake_up(&c->wait);
}

void complete_all(struct completion *c)
{
	c->done = ~0U / 2;
	wake_up(&c->wait);
}

bool completion_done(struct completion *c)
{
	return c->done != 0;
}

/* Returns the ticks left when woken early, else 0. MAX_SCHEDULE_TIMEOUT means "until woken"; a wake that never comes is
 * cut at the shim's wait budget. */
long schedule_timeout(long timeout)
{
	long left = timeout > (long)LKPI_WAIT_BUDGET_TICKS ? (long)LKPI_WAIT_BUDGET_TICKS : timeout;

	lkpi_task_woken = false;
	while (left > 0 && !lkpi_task_woken)
		left = lkpi_wait_slice(NULL, left);
	return lkpi_task_woken ? left : 0;
}

/* A task that gives up the CPU can only wait for an interrupt or a tick here: one slice. */
void schedule(void)
{
	lkpi_wait_slice(NULL, 1);
}

long io_schedule_timeout(long timeout)
{
	return schedule_timeout(timeout);
}

/* Used as a delay: the whole time, whatever wakes. */
long schedule_timeout_uninterruptible(long timeout)
{
	long left = timeout > (long)LKPI_WAIT_BUDGET_TICKS ? (long)LKPI_WAIT_BUDGET_TICKS : timeout;

	while (left > 0)
		left = lkpi_wait_slice(NULL, left);
	return 0;
}

int cond_resched(void)
{
	lkpi_time_poll();
	return 0;
}

int num_online_cpus(void)
{
	return 1;
}

int smp_processor_id(void)
{
	return 0;
}

static void (*softirq_hook)(void);

/* The one deferred-poll hook (Linux: softirqs). Sleeps and waits run it after servicing an interrupt line so the
 * Wi-Fi set's NAPI polls RX the way NET_RX_SOFTIRQ would; the DRM set registers none. */
void lkpi_softirq_set(void (*run)(void))
{
	softirq_hook = run;
}

void lkpi_softirq_run(void)
{
	if (softirq_hook)
		softirq_hook();
}
