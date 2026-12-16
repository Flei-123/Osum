/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PM_DOMAIN_H
#define LKPI_LINUX_PM_DOMAIN_H
#include <linux/device.h>
static inline int dev_pm_domain_attach(struct device *dev, bool power_on) { (void)dev; (void)power_on; return 0; }
static inline void dev_pm_domain_detach(struct device *dev, bool power_off) { (void)dev; (void)power_off; }
#endif
