/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_CURRENT_H
#define LKPI_ASM_CURRENT_H
/* The task of the calling context; the shim runtime keeps it in sched.h's struct task_struct. */
struct task_struct;
extern struct task_struct *current;
#endif
