/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MEMORY_H
#define LKPI_LINUX_MEMORY_H
#include <linux/notifier.h>
/* Memory hotplug: the shim has a fixed memory map, so no notifier ever fires. */
struct memory_notify { unsigned long start_pfn; unsigned long nr_pages; int status_change_nid; };
#define MEM_GOING_OFFLINE 2
#define MEM_OFFLINE 4
static inline int register_memory_notifier(struct notifier_block *nb) { (void)nb; return 0; }
static inline void unregister_memory_notifier(struct notifier_block *nb) { (void)nb; }
#endif
