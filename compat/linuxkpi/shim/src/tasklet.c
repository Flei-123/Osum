// SPDX-License-Identifier: GPL-2.0-only
// Tasklets as work items of the high-priority queue: the shim runs them at the next top-level pump (src/sched.c),
// which is the first point where softirq-level code can run on one polled stack. The SCHED/disabled rules follow
// kernel/softirq.c: a disabled tasklet stays scheduled and runs when it is enabled again.
#include <linux/interrupt.h>
#include <linux/bitops.h>

static void tasklet_run(struct work_struct *work)
{
	struct tasklet_struct *t = container_of(work, struct tasklet_struct, run);

	if (atomic_read(&t->count))
		return; /* tasklet_enable() queues it again */
	clear_bit(TASKLET_STATE_SCHED, &t->state);
	if (t->use_callback)
		t->callback(t);
	else
		t->func(t->data);
}

static void tasklet_queue(struct tasklet_struct *t)
{
	if (test_and_set_bit(TASKLET_STATE_SCHED, &t->state))
		return;
	t->run.func = tasklet_run;
	queue_work(system_highpri_wq, &t->run);
}

void tasklet_setup(struct tasklet_struct *t, void (*callback)(struct tasklet_struct *))
{
	t->state = 0;
	atomic_set(&t->count, 0);
	t->callback = callback;
	t->use_callback = true;
	t->func = NULL;
	t->data = 0;
	INIT_LIST_HEAD(&t->run.entry);
}

void tasklet_schedule(struct tasklet_struct *t)
{
	tasklet_queue(t);
}

void tasklet_hi_schedule(struct tasklet_struct *t)
{
	tasklet_queue(t);
}

void tasklet_enable(struct tasklet_struct *t)
{
	if (atomic_dec_return(&t->count) == 0 && test_bit(TASKLET_STATE_SCHED, &t->state)) {
		clear_bit(TASKLET_STATE_SCHED, &t->state);
		tasklet_queue(t);
	}
}

void tasklet_disable_nosync(struct tasklet_struct *t)
{
	atomic_inc(&t->count);
}

bool tasklet_trylock(struct tasklet_struct *t)
{
	return !test_and_set_bit(TASKLET_STATE_RUN, &t->state);
}

void tasklet_unlock(struct tasklet_struct *t)
{
	clear_bit(TASKLET_STATE_RUN, &t->state);
}

/* Nothing else runs while the caller waits, so a held RUN bit can only be the caller's own and waiting would hang:
 * there is nothing to wait for. */
void tasklet_unlock_wait(struct tasklet_struct *t)
{
	(void)t;
}

void tasklet_unlock_spin_wait(struct tasklet_struct *t)
{
	tasklet_unlock_wait(t);
}

void tasklet_kill(struct tasklet_struct *t)
{
	/* A scheduled, enabled tasklet runs to completion first, as in Linux; a disabled one is dropped (Linux would spin). */
	if (test_bit(TASKLET_STATE_SCHED, &t->state) && !atomic_read(&t->count) && cancel_work(&t->run))
		tasklet_run(&t->run);
	clear_bit(TASKLET_STATE_SCHED, &t->state);
}
