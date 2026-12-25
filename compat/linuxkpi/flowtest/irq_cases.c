// SPDX-License-Identifier: GPL-2.0-only
// Threaded interrupt handlers on their own flow: one that wants a lock the interrupted flow holds waits instead of
// deadlocking it, its line is not served meanwhile, and free_irq() waits for it.
#include <linux/interrupt.h>
#include <linux/mutex.h>
#include "../shim/src/lkpi_common.h"
#include "flowtest.h"

#define TEST_IRQ 5U

static DEFINE_MUTEX(device_lock);
static unsigned int hard_runs, thread_runs;
static int cookie;

static irqreturn_t hard_handler(int irq, void *data)
{
	hard_runs++;
	return IRQ_WAKE_THREAD;
}

static irqreturn_t thread_handler(int irq, void *data)
{
	mutex_lock(&device_lock);
	thread_runs++;
	mutex_unlock(&device_lock);
	return IRQ_HANDLED;
}

static void interrupt_while_locked(void)
{
	request_threaded_irq(TEST_IRQ, hard_handler, thread_handler, IRQF_ONESHOT, "test-irq", &cookie);
	mutex_lock(&device_lock);
	lkpi_irq_poll();
}

void case_irq_thread_waits(void)
{
	interrupt_while_locked();
	flow_check(hard_runs == 1 && !thread_runs, "irq: the thread waits for the lock of the interrupted flow");
	lkpi_irq_poll();
	flow_check(hard_runs == 1, "irq: the line is not served while its thread runs");
	mutex_unlock(&device_lock);
	flow_settle();
	flow_check(thread_runs == 1, "irq: the thread finishes after the unlock");
	lkpi_irq_poll();
	flow_check(hard_runs == 2 && thread_runs == 2, "irq: the line is served again");
	flow_check(!flow_log_has("deadlock"), "irq: nothing is reported");
}

void case_free_irq_waits_for_the_thread(void)
{
	interrupt_while_locked();
	mutex_unlock(&device_lock);
	free_irq(TEST_IRQ, &cookie);
	flow_check(thread_runs == 1, "free_irq: returns only after the waiting thread finished");
	lkpi_irq_poll();
	flow_check(hard_runs == 1, "free_irq: the handler is gone");
}

/* free_irq() under the lock the thread waits for: a deadlock in Linux, too. */
void case_free_irq_deadlock_drops_the_thread(void)
{
	interrupt_while_locked();
	free_irq(TEST_IRQ, &cookie);
	flow_check(flow_log_has("lkpi: deadlock: module call waits for test-irq"), "free_irq: the deadlock is reported");
	mutex_unlock(&device_lock);
	flow_settle();
	flow_check(!thread_runs && !mutex_is_locked(&device_lock), "free_irq: the dropped thread never runs on");
}
