/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PM_H
#define LKPI_LINUX_PM_H
#include <linux/device.h>
/* struct dev_pm_ops lives in device.h; the power message types are what drivers branch on. */
typedef struct pm_message { int event; } pm_message_t;
#define PM_EVENT_SUSPEND 0x0002
#define PM_EVENT_RESUME 0x0010
#endif
