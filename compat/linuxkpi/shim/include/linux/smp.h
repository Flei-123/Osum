/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SMP_H
#define LKPI_LINUX_SMP_H
#include <linux/cpu.h>
#include <linux/preempt.h>
typedef void (*smp_call_func_t)(void *info);
/* One CPU: "every CPU" is the caller. */
static inline void on_each_cpu(smp_call_func_t func, void *info, int wait) { (void)wait; func(info); }
static inline int smp_call_function_single(int cpu, smp_call_func_t func, void *info, int wait) { (void)cpu; (void)wait; func(info); return 0; }
#define raw_smp_processor_id() smp_processor_id()
#endif
