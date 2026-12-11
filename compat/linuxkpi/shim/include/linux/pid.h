/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PID_H
#define LKPI_LINUX_PID_H
#include <linux/types.h>
struct pid;
struct pid *get_pid(struct pid *pid);
void put_pid(struct pid *pid);
pid_t pid_nr(struct pid *pid);
#endif
