/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SCHED_H
#define LKPI_LINUX_SCHED_H
#include <linux/kernel.h>
#include <asm/processor.h>
#include <linux/jiffies.h>
#include <linux/rcupdate.h>
#include <linux/wait.h>
#include <linux/completion.h>
#include <linux/seqlock.h>
/* Linux sched.h pulls the rbtree types in; the shim only has them when the tree supplies the real header. */
#if __has_include(<linux/rbtree_types.h>)
#include <linux/rbtree_types.h>
#endif
#define TASK_COMM_LEN 16
#define PF_KTHREAD 0x00200000
#define PF_EXITING 0x00000004
#define SIGKILL 9
#define CAP_SYS_ADMIN 21
bool capable(int cap);
struct task_struct { int exit_code; int pid; int tgid; unsigned int flags; char comm[TASK_COMM_LEN]; struct task_struct *group_leader; };
extern struct task_struct *current;
#define TASK_RUNNING 0
#define TASK_INTERRUPTIBLE 1
#define TASK_UNINTERRUPTIBLE 2
#define TASK_NORMAL (TASK_INTERRUPTIBLE | TASK_UNINTERRUPTIBLE)
#define MAX_SCHEDULE_TIMEOUT 0x7fffffffffffffffL
void schedule(void);
long schedule_timeout(long timeout);
int cond_resched(void);
int signal_pending(struct task_struct *task);
#define set_current_state(s) do { } while (0)
#define __set_current_state(s) do { } while (0)
int wake_up_state(struct task_struct *p, unsigned int state);
#define in_interrupt() 0
#define in_softirq() 0
#define in_atomic() 0
#define in_task() 1
#endif
