/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PM_H
#define LKPI_LINUX_PM_H
#include <linux/device.h>
/* struct dev_pm_ops lives in device.h; the power message types are what drivers branch on. */
typedef struct pm_message { int event; } pm_message_t;
#define PM_EVENT_SUSPEND 0x0002
#define PM_EVENT_RESUME 0x0010
#ifndef DPM_FLAG_NO_DIRECT_COMPLETE
#define DPM_FLAG_NO_DIRECT_COMPLETE (1 << 0)
#endif
#ifndef DPM_FLAG_SMART_PREPARE
#define DPM_FLAG_SMART_PREPARE (1 << 1)
#endif
#ifndef DPM_FLAG_SMART_SUSPEND
#define DPM_FLAG_SMART_SUSPEND (1 << 2)
#endif
#ifndef DPM_FLAG_MAY_SKIP_RESUME
#define DPM_FLAG_MAY_SKIP_RESUME (1 << 3)
#endif
extern const char power_group_name[];
static inline void dev_pm_set_driver_flags(struct device *dev, u32 flags) { dev->power.driver_flags = flags; }
#endif
