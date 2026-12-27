#include "flow.h"
#include "lkpi_common.h"
#include <linux/completion.h>
#include <linux/cpu.h>
#include <linux/sched.h>
#include <linux/timer.h>
#include <linux/wait.h>

static struct list_head armed = LIST_HEAD_INIT(armed);

int mod_timer(struct timer_list *timer, unsigned long expires)
{
	int was_pending = lkpi_linked(&timer->entry);

	lkpi_unlink(&timer->entry);
	timer->expires = expires;
	list_add_tail(&timer->entry, &armed);
	return was_pending;
}

int del_timer(struct timer_list *timer)
{
	int was_pending = lkpi_linked(&timer->entry);

	lkpi_unlink(&timer->entry);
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
	return lkpi_linked(&timer->entry);
}

void lkpi_timers_run(unsigned long now)
{
	struct timer_list *timer, *next;

	jiffies = now;
	jiffies_64 = now;
	list_for_each_entry_safe(timer, next, &armed, entry) {
		if (time_after(timer->expires, now))
			continue;
		lkpi_unlink(&timer->entry);
		timer->function(timer);
	}
}

long lkpi_wait_slice(wait_queue_head_t *q, long timeout)
{
	unsigned long started = jiffies;
	unsigned long spent;

	(void)q;
	if (lkpi_call_signal())
		return timeout;
	lkpi_time_sleep_ns(LKPI_NS_PER_JIFFY);
	lkpi_irq_poll();
	lkpi_softirq_run();
	lkpi_flows_resume();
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

/* A wait that outlives the shim's budget is reported like an interrupted one. */
int wait_for_completion_interruptible(struct completion *c)
{
	unsigned long until = jiffies + LKPI_WAIT_BUDGET_TICKS;

	while (!c->done && !signal_pending(current) && time_before(jiffies, until))
		lkpi_wait_slice(&c->wait, 1);
	return try_wait_for_completion(c) ? 0 : -ERESTARTSYS;
}

long wait_for_completion_interruptible_timeout(struct completion *c, unsigned long timeout)
{
	long left = (long)timeout;

	while (!c->done && left > 0 && !signal_pending(current))
		left = lkpi_wait_slice(&c->wait, left);
	if (!try_wait_for_completion(c))
		return left > 0 ? -ERESTARTSYS : 0;
	return left > 0 ? left : 1;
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
	lkpi_time_resched();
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
