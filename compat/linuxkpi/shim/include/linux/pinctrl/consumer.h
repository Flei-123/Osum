/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PINCTRL_CONSUMER_H
#define LKPI_LINUX_PINCTRL_CONSUMER_H
#include <linux/device.h>
struct pinctrl;
#include <linux/err.h>
/* No pinctrl subsystem on x86 PCI GPUs. */
static inline struct pinctrl *devm_pinctrl_get_select(struct device *dev, const char *name) { (void)dev; (void)name; return ERR_PTR(-ENODEV); }
#endif
