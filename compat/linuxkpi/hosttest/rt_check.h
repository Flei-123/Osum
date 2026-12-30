/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_RT_CHECK_H
#define LKPI_RT_CHECK_H
#include <linux/kernel.h>
/* The check counter of the binary (wifi_rt_harness.c, heap_harness.c): the test files linked into it report through it. */
void check(bool ok, const char *what);
/* rt_deferred_paths.c: wait queues, hrtimers, tasklets, completions on the real sched.c/time.c. */
void deferred_paths(void);
/* rt_poll_paths.c: busy waits. rt_clock_step: what each kernel clock read adds (0 = the clock stands). */
void poll_paths(void);
void rt_clock_step(unsigned long long ns);
/* rt_sg_tables.c: scatterlist tables of several arrays. */
void sg_table_paths(void);
/* heap_caches.c: object caches on the real heap. */
void object_caches(void);
size_t lkpi_heap_used(void);
#endif
