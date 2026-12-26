/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_FLOWTEST_H
#define LKPI_FLOWTEST_H
#include <linux/kernel.h>
#include <linux/workqueue.h>

/* One freestanding binary; each case runs in its own process (argv[1]) because a broken rule may hang or halt. The
 * `_halts` cases end in the fault the kernel unwinds, so the gate expects them to die of it. */
void flow_check(bool cond, const char *name);
/* Lets deferred work run: a sleep of the module's flow is where items start and waiting ones go on. */
void flow_settle(void);
/* Library WARNs since the last call; a case that provokes one takes it so the end-of-case check stays about surprises. */
int flow_take_warnings(void);
/* True when the shim printed a line that contains <needle>. */
bool flow_log_has(const char *needle);

#define FLOW_CASES(X) \
	X(commit_flush) X(commit_wait) \
	X(mutex_parks_only_the_waiter) X(mutex_cycle_halts) X(mutex_cycle_interruptible) X(mutex_recursion_halts) \
	X(rwsem_and_semaphore) X(endless_wait_ends) \
	X(ww_younger_dies) X(ww_older_waits) X(ww_cycle_halts) \
	X(ordered_queue) X(one_instance_at_a_time) X(cancel_waits_for_the_instance) X(cancel_deadlock_drops_the_item) \
	X(item_wait_resumes_parked_items) X(destroy_drains) X(drain_finishes_parked_work) X(kthread_work_that_waits) \
	X(irq_thread_waits) X(free_irq_waits_for_the_thread) X(free_irq_deadlock_drops_the_thread)

#define FLOW_DECLARE_CASE(name) void case_##name(void);
FLOW_CASES(FLOW_DECLARE_CASE)
#endif
