/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PERF_EVENT_H
#define LKPI_LINUX_PERF_EVENT_H
#include <linux/types.h>
#include <linux/list.h>
#include <linux/device.h>
#include <asm/local64.h>
#include_next <linux/perf_event.h>
/* The members a GPU PMU driver registers and reads; the perf core itself is not part of the shim (measured gap). */
struct perf_event;
struct pmu {
	struct list_head entry;
	struct module *module;
	struct device *dev;
	const struct attribute_group **attr_groups;
	const char *name;
	int type;
	unsigned int capabilities;
	int task_ctx_nr;
	int (*event_init)(struct perf_event *event);
	void (*event_destroy)(struct perf_event *event);
	int (*add)(struct perf_event *event, int flags);
	void (*del)(struct perf_event *event, int flags);
	void (*start)(struct perf_event *event, int flags);
	void (*stop)(struct perf_event *event, int flags);
	void (*read)(struct perf_event *event);
	int (*event_idx)(struct perf_event *event);
};
struct hw_perf_event {
	u64 config;
	unsigned long config_base;
	unsigned long event_base;
	int idx;
	int state;
	local64_t prev_count;
};
struct perf_event {
	struct pmu *pmu;
	struct perf_event_attr attr;
	struct hw_perf_event hw;
	local64_t count;
	int cpu;
	struct perf_event *parent;
	void (*destroy)(struct perf_event *event);
};
#define PERF_PMU_CAP_NO_INTERRUPT 0x0001
#define PERF_PMU_CAP_NO_EXCLUDE 0x0040
#define PERF_EF_START 0x01
#define PERF_EF_RELOAD 0x02
#define PERF_EF_UPDATE 0x04
#define PERF_HES_STOPPED 0x01
#define PERF_HES_UPTODATE 0x02
#define perf_invalid_context (-1)
int perf_pmu_register(struct pmu *pmu, const char *name, int type);
void perf_pmu_unregister(struct pmu *pmu);
struct perf_pmu_events_attr {
	struct device_attribute attr;
	u64 id;
	const char *event_str;
};
ssize_t perf_event_sysfs_show(struct device *dev, struct device_attribute *attr, char *page);
#if __has_include(<linux/cpuhotplug.h>)
#include <linux/cpuhotplug.h>
#endif
#endif
