/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_STOP_MACHINE_H
#define LKPI_LINUX_STOP_MACHINE_H
#include <linux/types.h>
typedef int (*cpu_stop_fn_t)(void *arg);
/* One CPU: running the function in place is stopping the machine. */
static inline int stop_machine(cpu_stop_fn_t fn, void *data, const void *cpus) { (void)cpus; return fn(data); }
#endif
