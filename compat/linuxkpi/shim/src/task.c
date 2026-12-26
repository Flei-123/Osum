#include "flow.h"
#include "lkpi_common.h"
#include <linux/sched.h>
#include <linux/string.h>

/* The shim runs every driver path on one polled stack inside the module: there is exactly one task context, it never
 * sleeps on a wait queue (waits poll). The one signal it can get is lkpi_call_signal(). */
static struct task_struct module_task = { .comm = "lkpi", .pid = 1, .tgid = 1, .flags = PF_KTHREAD };
struct task_struct *current = &module_task;
/* Modules load into a booted kernel: drivers that skip work during early boot or shutdown must see a running system. */
enum system_states system_state = SYSTEM_RUNNING;

char *__get_task_comm(char *to, size_t len, struct task_struct *tsk)
{
	size_t n;

	if (!len)
		return to;
	for (n = 0; n + 1 < len && n < TASK_COMM_LEN && tsk->comm[n]; n++)
		to[n] = tsk->comm[n];
	memset(to + n, 0, len - n);
	return to;
}

/* A process's system call must not wait in here: the kernel's lock is held and interrupts are off. Its first wait gets a
 * "signal" instead, the driver unwinds as Linux code does, and the kernel starts the call again after a sleep. Later waits
 * of the same call are ones the driver cannot give up; they really wait. */
static bool call_restartable;
static bool call_signalled;

void lkpi_call_begin(void)
{
	call_restartable = true;
	call_signalled = false;
}

/* True when the call was asked to give up a wait. */
bool lkpi_call_end(void)
{
	call_restartable = false;
	return call_signalled;
}

/* Asked before a wait sleeps. Deferred work that runs inside a call is not the process. */
bool lkpi_call_signal(void)
{
	if (!call_restartable || call_signalled || lkpi_flow_is_item())
		return false;
	call_signalled = true;
	lkpi_task_woken = true;
	return true;
}

int signal_pending(struct task_struct *task)
{
	(void)task;
	return call_restartable && call_signalled && !lkpi_flow_is_item();
}

int signal_pending_state(unsigned int state, struct task_struct *p)
{
	return (state & TASK_INTERRUPTIBLE) && signal_pending(p);
}

int cond_resched_lock(spinlock_t *lock)
{
	(void)lock;
	return 0;
}

void sched_set_fifo(struct task_struct *p)
{
	(void)p;
}

/* Single-task shim: a pid handle simply points back to the owning task_struct. */
struct pid {
	struct task_struct *task;
};

static struct pid module_pid = { .task = &module_task };

struct pid *get_task_pid(struct task_struct *task, enum pid_type type)
{
	(void)task;
	(void)type;
	return &module_pid;
}

struct pid *get_pid(struct pid *pid)
{
	return pid;
}

void put_pid(struct pid *pid)
{
	(void)pid;
}

pid_t pid_nr(struct pid *pid)
{
	return (pid && pid->task) ? pid->task->pid : 0;
}

struct task_struct *pid_task(struct pid *pid, enum pid_type type)
{
	(void)type;
	return pid ? pid->task : NULL;
}

pid_t task_pid_nr(struct task_struct *tsk)
{
	return tsk ? tsk->pid : 0;
}

pid_t task_pid_vnr(struct task_struct *tsk)
{
	return task_pid_nr(tsk);
}

/* One flow of control: the only task that can sleep is the running one, and only work, a timer or an interrupt served inside
 * its wait slice can wake it (schedule_timeout() in sched.c then returns early, as dma_fence_default_wait() needs). */
bool lkpi_task_woken;

int wake_up_state(struct task_struct *p, unsigned int state)
{
	(void)state;
	if (p == current)
		lkpi_task_woken = true;
	return 0;
}

int wake_up_process(struct task_struct *p)
{
	return wake_up_state(p, TASK_NORMAL);
}
