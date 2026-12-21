/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PID_H
#define LKPI_LINUX_PID_H
#include <linux/types.h>
struct pid;
struct task_struct;
enum pid_type { PIDTYPE_PID, PIDTYPE_TGID, PIDTYPE_PGID, PIDTYPE_SID, PIDTYPE_MAX };
struct pid *get_task_pid(struct task_struct *task, enum pid_type type);
pid_t pid_vnr(struct pid *pid);
struct pid *get_pid(struct pid *pid);
void put_pid(struct pid *pid);
pid_t pid_nr(struct pid *pid);
struct task_struct;
struct task_struct *pid_task(struct pid *pid, enum pid_type type);
pid_t task_pid_nr(struct task_struct *tsk);
pid_t task_pid_vnr(struct task_struct *tsk);
#endif
