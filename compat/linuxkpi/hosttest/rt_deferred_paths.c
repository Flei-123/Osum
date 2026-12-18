// SPDX-License-Identifier: GPL-2.0-only
// Deferred-execution runtime (src/waitq.c, hrtimer.c, tasklet.c and the completion/schedule additions of sched.c) on
// the real jiffy clock: time only moves through lkpi_time_advance_ns(), so every expiry below is exact.
#include "rt_check.h"
#include <linux/hrtimer.h>
#include <linux/interrupt.h>
#include <linux/completion.h>
#include <linux/delay.h>
#include <linux/sched.h>
#include <linux/wait.h>
#include <linux/random.h>
#include <linux/timekeeping.h>
#include "lkpi_common.h"

#define TICK_NS LKPI_NS_PER_JIFFY
#define MS_NS NSEC_PER_MSEC
#define HRT_DELAY_TICKS 5
#define WAIT_TICKS 3

static int hrt_runs;
static int hrt_restarts_left;
static ktime_t hrt_interval;
static int cancel_result;

static void advance_ticks(unsigned int ticks)
{
	lkpi_time_advance_ns((u64)ticks * TICK_NS, true);
}

static enum hrtimer_restart hrt_count(struct hrtimer *timer)
{
	(void)timer;
	hrt_runs++;
	return HRTIMER_NORESTART;
}

static enum hrtimer_restart hrt_periodic(struct hrtimer *timer)
{
	hrt_runs++;
	if (!hrt_restarts_left--)
		return HRTIMER_NORESTART;
	hrtimer_forward_now(timer, hrt_interval);
	return HRTIMER_RESTART;
}

static enum hrtimer_restart hrt_self_cancel(struct hrtimer *timer)
{
	cancel_result = hrtimer_try_to_cancel(timer);
	return HRTIMER_NORESTART;
}

static void hrtimer_arithmetic(void)
{
	struct hrtimer t;
	const ktime_t hundred = 100 * MS_NS;

	hrtimer_init(&t, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	t.node.expires = hundred;
	check(hrtimer_forward(&t, 50 * MS_NS, hundred) == 0 && t.node.expires == hundred, "hrtimer_forward before the expiry changes nothing");
	check(hrtimer_forward(&t, 150 * MS_NS, hundred) == 1 && t.node.expires == 2 * hundred, "hrtimer_forward within one interval moves one interval");
	t.node.expires = hundred;
	check(hrtimer_forward(&t, 350 * MS_NS, hundred) == 3 && t.node.expires == 4 * hundred, "hrtimer_forward past three intervals reports 3 overruns and ends after now");
	t.node.expires = hundred;
	check(hrtimer_forward(&t, 300 * MS_NS, hundred) == 3 && t.node.expires == 4 * hundred, "hrtimer_forward onto an interval edge steps beyond now");
	hrtimer_add_expires_ns(&t, 7);
	check(t.node.expires == 4 * hundred + 7, "hrtimer_add_expires_ns moves the expiry");
}

static void hrtimer_paths(void)
{
	struct hrtimer t;

	hrtimer_arithmetic();
	hrtimer_init(&t, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	t.function = hrt_count;
	hrt_runs = 0;
	hrtimer_start(&t, HRT_DELAY_TICKS * TICK_NS, HRTIMER_MODE_REL);
	check(hrtimer_active(&t), "a started hrtimer is active");
	advance_ticks(HRT_DELAY_TICKS - 1);
	check(hrt_runs == 0, "an hrtimer waits for its expiry");
	advance_ticks(1);
	check(hrt_runs == 1 && !hrtimer_active(&t), "an hrtimer runs once at its expiry and goes inactive");
	hrtimer_start(&t, HRT_DELAY_TICKS * TICK_NS, HRTIMER_MODE_REL);
	check(hrtimer_cancel(&t) == 1 && hrtimer_cancel(&t) == 0, "hrtimer_cancel reports a queued timer once");
	advance_ticks(HRT_DELAY_TICKS * 2);
	check(hrt_runs == 1, "a cancelled hrtimer never runs");
	hrtimer_start(&t, ktime_get() + 2 * HRT_DELAY_TICKS * TICK_NS, HRTIMER_MODE_ABS);
	advance_ticks(HRT_DELAY_TICKS);
	check(hrt_runs == 1, "an absolute hrtimer is not taken as relative");
	advance_ticks(HRT_DELAY_TICKS + 1);
	check(hrt_runs == 2, "an absolute hrtimer runs at its time");
}

static void hrtimer_restart_paths(void)
{
	struct hrtimer t;

	hrtimer_init(&t, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	t.function = hrt_periodic;
	hrt_runs = 0;
	hrt_restarts_left = 2;
	hrt_interval = 2 * TICK_NS;
	hrtimer_start(&t, 2 * TICK_NS, HRTIMER_MODE_REL);
	advance_ticks(2);
	check(hrt_runs == 1 && hrtimer_active(&t), "a restarting hrtimer is armed again");
	advance_ticks(2);
	advance_ticks(2);
	check(hrt_runs == 3 && !hrtimer_active(&t), "a restarting hrtimer runs once per interval and stops with NORESTART");
	hrtimer_init(&t, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	t.function = hrt_self_cancel;
	hrtimer_start(&t, TICK_NS, HRTIMER_MODE_REL);
	advance_ticks(1);
	check(cancel_result == -1, "hrtimer_try_to_cancel inside the callback reports -1");
}

static int tasklet_runs;
static unsigned long tasklet_seen;

static void tasklet_old_style(unsigned long data)
{
	tasklet_runs++;
	tasklet_seen = data;
}

static void tasklet_new_style(struct tasklet_struct *t)
{
	tasklet_runs++;
	tasklet_seen = (unsigned long)t;
}

static void tasklet_paths(void)
{
	struct tasklet_struct t;

	tasklet_init(&t, tasklet_old_style, 42);
	tasklet_runs = 0;
	tasklet_schedule(&t);
	tasklet_schedule(&t);
	check(tasklet_runs == 0, "a scheduled tasklet does not run inside the call");
	lkpi_work_run();
	check(tasklet_runs == 1 && tasklet_seen == 42, "a tasklet scheduled twice runs once with its data");
	tasklet_hi_schedule(&t);
	lkpi_work_run();
	check(tasklet_runs == 2, "a tasklet can be scheduled again after it ran");
	tasklet_disable_nosync(&t);
	tasklet_schedule(&t);
	lkpi_work_run();
	check(tasklet_runs == 2, "a disabled tasklet stays pending");
	tasklet_enable(&t);
	lkpi_work_run();
	check(tasklet_runs == 3, "enabling a disabled, scheduled tasklet runs it once");
	tasklet_schedule(&t);
	tasklet_kill(&t);
	check(tasklet_runs == 4, "tasklet_kill lets a scheduled tasklet finish");
	lkpi_work_run();
	check(tasklet_runs == 4, "a killed tasklet is not queued any more");
	tasklet_setup(&t, tasklet_new_style);
	tasklet_schedule(&t);
	lkpi_work_run();
	check(tasklet_runs == 5 && tasklet_seen == (unsigned long)&t, "tasklet_setup passes the tasklet to its callback");
	check(tasklet_trylock(&t) && !tasklet_trylock(&t), "tasklet_trylock takes the RUN bit once");
	tasklet_unlock(&t);
	check(tasklet_trylock(&t), "tasklet_unlock releases the RUN bit");
}

struct wake_probe {
	struct wait_queue_entry entry;
	int woken;
};

static int probe_wake(struct wait_queue_entry *entry, unsigned int mode, int sync, void *key)
{
	(void)mode;
	(void)sync;
	(void)key;
	container_of(entry, struct wake_probe, entry)->woken++;
	return 1;
}

static void probe_init(struct wake_probe *p, unsigned int flags)
{
	p->woken = 0;
	p->entry.flags = flags;
	p->entry.private = NULL;
	p->entry.func = probe_wake;
	INIT_LIST_HEAD(&p->entry.entry);
}

static void waitq_entry_paths(void)
{
	wait_queue_head_t q;
	struct wake_probe one, two;
	DEFINE_WAIT(auto_entry);

	init_waitqueue_head(&q);
	check(!waitqueue_active(&q), "a new wait queue is empty");
	probe_init(&one, 0);
	probe_init(&two, 0);
	add_wait_queue(&q, &one.entry);
	add_wait_queue(&q, &two.entry);
	wake_up(&q);
	check(one.woken == 1 && two.woken == 1, "wake_up calls every non-exclusive entry");
	remove_wait_queue(&q, &one.entry);
	wake_up(&q);
	check(one.woken == 1 && two.woken == 2, "a removed entry is not called");
	remove_wait_queue(&q, &two.entry);
	probe_init(&one, 0);
	probe_init(&two, 0);
	add_wait_queue_exclusive(&q, &one.entry);
	add_wait_queue_exclusive(&q, &two.entry);
	wake_up(&q);
	check(one.woken == 1 && two.woken == 0, "wake_up wakes one exclusive entry only");
	wake_up_all(&q);
	check(one.woken == 2 && two.woken == 1, "wake_up_all wakes every exclusive entry");
	remove_wait_queue(&q, &one.entry);
	remove_wait_queue(&q, &two.entry);
	prepare_to_wait(&q, &auto_entry, TASK_UNINTERRUPTIBLE);
	check(waitqueue_active(&q), "prepare_to_wait queues the entry");
	wake_up(&q);
	check(!waitqueue_active(&q), "autoremove_wake_function takes the entry off the queue");
	finish_wait(&q, &auto_entry);
	check(!waitqueue_active(&q), "finish_wait on a woken entry is harmless");
	prepare_to_wait(&q, &auto_entry, TASK_UNINTERRUPTIBLE);
	finish_wait(&q, &auto_entry);
	check(!waitqueue_active(&q), "finish_wait takes a waiting entry off the queue");
}

static void wait_woken_paths(void)
{
	wait_queue_head_t q;
	struct wait_queue_entry entry;
	unsigned long start;

	init_waitqueue_head(&q);
	entry.flags = 0;
	entry.private = NULL;
	entry.func = woken_wake_function;
	INIT_LIST_HEAD(&entry.entry);
	add_wait_queue(&q, &entry);
	wake_up(&q);
	check(entry.flags & WQ_FLAG_WOKEN, "woken_wake_function marks the entry");
	start = jiffies;
	check(wait_woken(&entry, TASK_UNINTERRUPTIBLE, WAIT_TICKS) == WAIT_TICKS && jiffies == start, "wait_woken returns at once for a woken entry");
	check(!(entry.flags & WQ_FLAG_WOKEN), "wait_woken consumes the wake-up");
	check(wait_woken(&entry, TASK_UNINTERRUPTIBLE, WAIT_TICKS) == 0 && jiffies >= start + WAIT_TICKS, "wait_woken sleeps the whole timeout without a wake-up");
	remove_wait_queue(&q, &entry);
}

static unsigned long bit_word;

static void clear_bit_timer(struct timer_list *timer)
{
	(void)timer;
	clear_and_wake_up_bit(3, &bit_word);
}

static void bit_wait_paths(void)
{
	struct timer_list timer;
	unsigned long start;

	bit_word = 0;
	check(wait_on_bit(&bit_word, 3, TASK_UNINTERRUPTIBLE) == 0, "wait_on_bit returns at once for a clear bit");
	bit_word = 1UL << 3;
	timer_setup(&timer, clear_bit_timer, 0);
	mod_timer(&timer, jiffies + WAIT_TICKS);
	start = jiffies;
	check(wait_on_bit(&bit_word, 3, TASK_UNINTERRUPTIBLE) == 0 && !(bit_word & (1UL << 3)), "wait_on_bit ends when another context clears the bit");
	check(jiffies - start < LKPI_WAIT_BUDGET_TICKS, "wait_on_bit does not wait for the whole budget when the bit clears");
	bit_word = 1UL << 3;
	check(wait_on_bit(&bit_word, 3, TASK_UNINTERRUPTIBLE) == -EINTR, "wait_on_bit gives up after the wait budget");
	check(__var_waitqueue(&bit_word) == __var_waitqueue(&bit_word), "one variable always hashes to one wait queue");
}

static void completion_paths(void)
{
	struct completion done;
	unsigned long start;

	init_completion(&done);
	check(!try_wait_for_completion(&done), "try_wait_for_completion fails on a pending completion");
	complete(&done);
	check(try_wait_for_completion(&done) && !try_wait_for_completion(&done), "try_wait_for_completion consumes one completion");
	complete(&done);
	check(wait_for_completion_interruptible(&done) == 0, "an interruptible wait returns 0 for a completed one");
	start = jiffies;
	check(wait_for_completion_interruptible_timeout(&done, WAIT_TICKS) == 0 && jiffies >= start + WAIT_TICKS, "an interruptible wait with timeout returns 0 when it expires");
	complete(&done);
	check(wait_for_completion_interruptible_timeout(&done, WAIT_TICKS) > 0, "an interruptible wait with timeout returns the time left on completion");
	start = jiffies;
	schedule();
	check(jiffies > start, "schedule() lets one tick pass");
}

#define DRAWS 700
#define BUCKETS 7
#define MIN_PER_BUCKET 40 /* 100 expected per bucket: a skewed generator misses this by a wide margin */
#define MSLEEP_MS 8

static void clock_paths(void)
{
	u64 before = ktime_get_raw_ns(), local = local_clock();
	unsigned long start = jiffies;

	lkpi_time_advance_ns(5 * TICK_NS, true);
	check(ktime_get_raw_ns() - before >= 5 * TICK_NS && local_clock() - local >= 5 * TICK_NS, "the raw clock and local_clock move with the shim clock");
	check(ktime_get_raw_fast_ns() >= ktime_get_raw_ns() - TICK_NS && (u64)ktime_get_raw() >= before, "the fast raw clock and ktime_get_raw read the same clock");
	start = jiffies;
	check(msleep_interruptible(MSLEEP_MS) == 0 && jiffies - start >= MSLEEP_MS * MS_NS / TICK_NS, "msleep_interruptible sleeps to its end and has 0 ms left");
}

static void random_paths(void)
{
	unsigned int seen[BUCKETS] = { 0 }, i, spread_ok = 1, big_seen = 0, nonzero = 0;
	unsigned char bytes[64] = { 0 };
	u32 value;
	u64 big;

	for (i = 0; i < DRAWS; i++) {
		value = get_random_u32_below(BUCKETS);
		if (value >= BUCKETS) {
			spread_ok = 0;
			break;
		}
		seen[value]++;
	}
	check(spread_ok, "get_random_u32_below stays below its ceiling");
	for (i = 0; i < BUCKETS; i++)
		spread_ok &= seen[i] >= MIN_PER_BUCKET;
	check(spread_ok, "get_random_u32_below reaches every value about equally often");
	check(get_random_u32_below(1) == 0 && get_random_u32_below(1) == 0, "get_random_u32_below(1) is always 0");
	for (i = 0; i < DRAWS; i++) {
		big = get_random_u64();
		big_seen |= !!(big >> 32);
	}
	check(big_seen, "get_random_u64 fills the upper half too");
	get_random_bytes(bytes, sizeof(bytes));
	for (i = 0; i < sizeof(bytes); i++)
		nonzero += bytes[i] != 0;
	check(nonzero > sizeof(bytes) / 2, "get_random_bytes fills the whole buffer");
}

void deferred_paths(void)
{
	clock_paths();
	random_paths();
	hrtimer_paths();
	hrtimer_restart_paths();
	tasklet_paths();
	waitq_entry_paths();
	wait_woken_paths();
	bit_wait_paths();
	completion_paths();
}
