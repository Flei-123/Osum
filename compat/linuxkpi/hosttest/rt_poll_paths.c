// SPDX-License-Identifier: GPL-2.0-only
// Busy waits (time.c): a wait on jiffies ends even though nothing but the driver runs, and no timer runs inside one.
#include <asm/processor.h>
#include <linux/delay.h>
#include <linux/jiffies.h>
#include <linux/sched.h>
#include <linux/timer.h>
#include "lkpi_common.h"
#include "rt_check.h"

/* Earlier paths ran the shim clock ahead of the fake kernel clock: a big step catches it up within the rounds. */
#define CLOCK_STEP_NS 1000000ULL
#define SPIN_ROUNDS 100000
#define SPIN_JIFFIES 2
#define SPIN_DELAY_MS 20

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

static int timer_runs;

static void count_run(struct timer_list *timer)
{
	(void)timer;
	timer_runs++;
}

/* What i915 does under uncore->lock: arm the forcewake release timer, wake the GPU, busy-wait for its answer. */
static void timers_stay_out_of_busy_waits(void)
{
	struct timer_list timer;
	unsigned long end;
	u32 i;

	timer_setup(&timer, count_run, 0);
	timer_runs = 0;
	rt_clock_step(CLOCK_STEP_NS);
	mod_timer(&timer, jiffies + 1);
	end = jiffies + SPIN_JIFFIES;
	for (i = 0; i < SPIN_ROUNDS && time_before(jiffies, end); i++)
		cpu_relax();
	check(!time_before(jiffies, end) && timer_runs == 0, "cpu_relax runs no expired timer");
	mdelay(SPIN_DELAY_MS);
	check(timer_runs == 0 && timer_pending(&timer), "a busy delay runs no expired timer");
	cond_resched();
	check(timer_runs == 1, "cond_resched runs the timer that expired during the busy wait");
	mod_timer(&timer, jiffies + 1);
	udelay(SPIN_DELAY_MS * USEC_PER_MSEC);
	msleep(1);
	check(timer_runs == 2, "a sleep runs the timer that expired during a delay");
	rt_clock_step(0);
}

void poll_paths(void)
{
	busy_wait_paths();
	timers_stay_out_of_busy_waits();
}
