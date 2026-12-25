// SPDX-License-Identifier: GPL-2.0-only
// Busy waits (time.c): a wait on jiffies ends even though nothing but the driver runs.
#include <asm/processor.h>
#include <linux/jiffies.h>
#include <linux/sched.h>
#include "lkpi_common.h"
#include "rt_check.h"

/* Earlier paths ran the shim clock ahead of the fake kernel clock: a big step catches it up within the rounds. */
#define CLOCK_STEP_NS 1000000ULL
#define SPIN_ROUNDS 100000
#define SPIN_JIFFIES 2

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

void poll_paths(void)
{
	busy_wait_paths();
}
