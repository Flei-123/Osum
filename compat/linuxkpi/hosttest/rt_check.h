/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_RT_CHECK_H
#define LKPI_RT_CHECK_H
#include <linux/kernel.h>
/* The check counter of wifi_rt_harness.c: the runtime test files that run in the same binary report through it. */
void check(bool ok, const char *what);
/* rt_deferred_paths.c: wait queues, hrtimers, tasklets, completions on the real sched.c/time.c. */
void deferred_paths(void);
#endif
