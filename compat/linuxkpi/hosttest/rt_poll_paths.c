// SPDX-License-Identifier: GPL-2.0-only
// Busy waits and delays on the one stack (time.c): a wait on jiffies ends, and a delay under a held ww_mutex starts no work.
#include <asm/processor.h>
#include <linux/delay.h>
#include <linux/jiffies.h>
#include <linux/sched.h>
#include <linux/workqueue.h>
#include "lkpi_common.h"
#include "rt_check.h"

/* Earlier paths ran the shim clock ahead of the fake kernel clock: a big step catches it up within the rounds. */
#define CLOCK_STEP_NS 1000000ULL
#define SPIN_ROUNDS 100000
#define SPIN_JIFFIES 2
#define DELAY_MS 4

static u32 items_run;

static void count_item(struct work_struct *work)
{
	(void)work;
	items_run++;
}

/* A driver's busy wait (i2c-algo-bit's sclhi) has nothing but cpu_relax() or cond_resched() inside. */
static void busy_wait_paths(void)
{
	unsigned long end;
	u32 i;

	rt_clock_step(CLOCK_STEP_NS);
	end = jiffies + SPIN_JIFFIES;
	for (i = 0; i < SPIN_ROUNDS && time_before(jiffies, end); i++)
		cpu_relax();
	check(!time_before(jiffies, end), "cpu_relax lets a jiffies deadline expire");
	end = jiffies + SPIN_JIFFIES;
	for (i = 0; i < SPIN_ROUNDS && time_before(jiffies, end); i++)
		cond_resched();
	check(!time_before(jiffies, end), "cond_resched lets a jiffies deadline expire");
	rt_clock_step(0);
}

static void locked_delay_paths(void)
{
	struct work_struct item;

	INIT_WORK(&item, count_item);
	queue_work(system_wq, &item);
	lkpi_delay_locks_add(1);
	msleep(DELAY_MS);
	usleep_range(DELAY_MS, DELAY_MS);
	yield();
	check(items_run == 0, "no work item starts in a delay while a ww_mutex is held");
	schedule();
	check(items_run == 1, "a wait for an event still runs work while a ww_mutex is held");
	lkpi_delay_locks_add(-1);
	queue_work(system_wq, &item);
	msleep(DELAY_MS);
	check(items_run == 2, "a delay runs work again once the lock is gone");
}

void poll_paths(void)
{
	busy_wait_paths();
	locked_delay_paths();
}
