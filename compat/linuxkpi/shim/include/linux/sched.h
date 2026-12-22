/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SCHED_H
#define LKPI_LINUX_SCHED_H
#include <linux/pid.h>
#include <linux/preempt.h>
#include <linux/kernel.h>
#include <asm/processor.h>
#include <linux/jiffies.h>
#include <linux/rcupdate.h>
#include <linux/wait.h>
#include <linux/completion.h>
#include <linux/seqlock.h>
/* Linux sched.h pulls the rbtree types in; the shim only has them when the tree supplies the real header. */
#if __has_include(<linux/rbtree.h>)
#include <linux/rbtree.h>
#include <linux/timer.h>
#elif __has_include(<linux/rbtree_types.h>)
#include <linux/rbtree_types.h>
#include <linux/timer.h>
#endif
#define TASK_COMM_LEN 16
#define PF_KTHREAD 0x00200000
#define PF_EXITING 0x00000004
#define SIGKILL 9
#ifndef SIGTERM
#define SIGTERM 15
#endif
#ifndef SIGBUS
#define SIGBUS 7
#endif
#ifndef SIGSEGV
#define SIGSEGV 11
#endif
#define CAP_SYS_ADMIN 21
#define CAP_SYS_NICE 23
#ifndef CAP_CHECKPOINT_RESTORE
#define CAP_CHECKPOINT_RESTORE 40
#endif
bool capable(int cap);
bool perfmon_capable(void);
struct mm_struct;
struct task_struct { struct mm_struct *mm; struct mm_struct *active_mm; int exit_code; int pid; int tgid; unsigned int flags; char comm[TASK_COMM_LEN]; struct task_struct *group_leader; };
extern struct task_struct *current;
static inline struct pid *task_tgid(struct task_struct *task) { return get_task_pid(task, PIDTYPE_TGID); }
#define TASK_RUNNING 0
#define TASK_INTERRUPTIBLE 1
#define TASK_UNINTERRUPTIBLE 2
#define TASK_NORMAL (TASK_INTERRUPTIBLE | TASK_UNINTERRUPTIBLE)
#define MAX_SCHEDULE_TIMEOUT 0x7fffffffffffffffL
void schedule(void);
long schedule_timeout(long timeout);
long io_schedule_timeout(long timeout);
/* Gives up the CPU without waiting for anything: a delay, not a wait (time.c). */
void yield(void);
long schedule_timeout_uninterruptible(long timeout);
int wake_up_process(struct task_struct *p);
int cond_resched(void);
int cond_resched_lock(spinlock_t *lock);
void sched_set_fifo(struct task_struct *p);
static inline bool current_is_kswapd(void) { return false; }
int signal_pending_state(unsigned int state, struct task_struct *p);
/* One CPU, no preemption: no other task is ever waiting for it. */
static inline int need_resched(void) { return 0; }
int signal_pending(struct task_struct *task);
#define set_current_state(s) do { } while (0)
#define __set_current_state(s) do { } while (0)
int wake_up_state(struct task_struct *p, unsigned int state);
char *__get_task_comm(char *to, size_t len, struct task_struct *tsk);
#define get_task_comm(buf, tsk) __get_task_comm(buf, sizeof(buf), tsk)
/* The one module task (task.c) lives as long as the module: references need no count. */
static inline struct task_struct *get_task_struct(struct task_struct *t) { return t; }
static inline void put_task_struct(struct task_struct *t) { (void)t; }
#endif
