/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CPUFREQ_H
#define LKPI_LINUX_CPUFREQ_H
#include <linux/types.h>
static inline unsigned int cpufreq_quick_get(unsigned int cpu) { (void)cpu; return 0; }
/* The members a driver reads; the governor machinery behind the policy is not part of the shim. */
struct cpufreq_cpuinfo {
	unsigned int max_freq;
	unsigned int min_freq;
	unsigned int transition_latency;
};
struct cpufreq_policy {
	unsigned int cpu;
	struct cpufreq_cpuinfo cpuinfo;
	unsigned int min;
	unsigned int max;
	unsigned int cur;
};
struct cpufreq_policy *cpufreq_cpu_get(unsigned int cpu);
void cpufreq_cpu_put(struct cpufreq_policy *policy);
#endif
