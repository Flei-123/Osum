/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CPUFREQ_H
#define LKPI_LINUX_CPUFREQ_H
#include <linux/types.h>
static inline unsigned int cpufreq_quick_get(unsigned int cpu) { (void)cpu; return 0; }
#endif
