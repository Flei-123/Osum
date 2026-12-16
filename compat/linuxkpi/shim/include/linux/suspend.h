/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SUSPEND_H
#define LKPI_LINUX_SUSPEND_H
#include <linux/pm.h>
#include <linux/notifier.h>
#define PM_SUSPEND_ON 0
#define PM_SUSPEND_TO_IDLE 1
#define PM_SUSPEND_MEM 3
#define PM_HIBERNATION_PREPARE 0x0001
#define PM_POST_HIBERNATION 0x0002
#define PM_SUSPEND_PREPARE 0x0003
#define PM_POST_SUSPEND 0x0004
int register_pm_notifier(struct notifier_block *nb);
int unregister_pm_notifier(struct notifier_block *nb);
typedef int suspend_state_t;
static inline void ksys_sync_helper(void) {}
#endif
